import Foundation

// The tab already on a page, for a link from another app (Settings › Links ›
// Go to a tab that has the page), Return in the address field from any app
// (Launcher.swift) and a sidebar bookmark (Bookmarks go to their open tab).
// One set of rules for all three: the same page, or redirected from it, the
// tab in front first, and never a private tab, a tab a script drives or a
// pin the window leaves out. Each caller keeps its own switch and where it
// looks.

extension Browser {
    /// Whether `tab` is on `url`, or asked for it and was redirected. `built`,
    /// not `web`, so looking never wakes a sleeping tab.
    static func shows(_ url: URL, in tab: Tab) -> Bool {
        samePage(url, tab.address) || samePage(url, tab.built?.backForwardList.currentItem?.initialURL)
    }

    /// The tab of this window's space on the page of `url`, or redirected
    /// from it, the one in front first. Never in a private window or tab,
    /// a tab a script drives, nor a pin the window leaves out. `markdown`: a
    /// file of this Mac shown as Markdown, found by its path.
    func openTab(for url: URL, markdown: Bool = false) -> Tab? {
        guard regularWindow else { return nil }
        return ([active].compactMap { $0 } + tabs).first { tab in
            if tab.shy || tab.bench || hides(tab) { return false }
            // File URLs delivered by Finder and WebKit can escape the same path differently.
            if markdown { return tab.showsMarkdown && tab.address?.standardizedFileURL.path == url.standardizedFileURL.path }
            return !tab.showsMarkdown && Browser.shows(url, in: tab)
        }
    }
}
