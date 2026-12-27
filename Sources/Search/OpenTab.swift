import Foundation
import WebKit

// The tab already on a page, for a link from another app (Settings › Links ›
// Go to a tab that has the page), Return in the address field from any app
// (Launcher.swift) and a sidebar bookmark (Bookmarks go to their open tab).
// One set of rules for all three: the same page whatever its #section or
// tracking parameters, or redirected from it, and never a private tab, a
// tab a script drives or a pin the window leaves out. Each caller keeps its
// own switch and where it looks.

extension Browser {
    /// Which page an address is: its history identity once tracking
    /// parameters are out, as Copy Clean Link takes them out, so the
    /// #section doesn't count. Nil for no address.
    static func pageKey(_ url: URL?) -> String? {
        url.map { History.identity(for: CleanLink.clean($0)) }
    }

    /// Whether `tab` is on `page` (pageKey), or asked for it and was
    /// redirected. `built`, not `web`, so looking never wakes a sleeping tab.
    static func shows(page: String?, in tab: Tab) -> Bool {
        guard let page else { return false }
        return pageKey(tab.address) == page || pageKey(tab.built?.backForwardList.currentItem?.initialURL) == page
    }

    /// Where a tab on the page of `url` goes for it: its own address with
    /// the link's #section, when the link has another one. Nil when it is
    /// there already, or the link names no section.
    static func section(_ url: URL, from here: URL?) -> URL? {
        guard let here, let wanted = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedFragment,
              !wanted.isEmpty, var parts = URLComponents(url: here, resolvingAgainstBaseURL: false),
              parts.percentEncodedFragment != wanted
        else { return nil }
        parts.percentEncodedFragment = wanted
        return parts.url
    }

    /// The tab of this window's space on the page of `url`, the one in front
    /// first: the same page whatever its #section or tracking parameters
    /// (pageKey), or redirected from it. Never in a private window or tab,
    /// a tab a script drives, nor a pin the window leaves out. `markdown`: a
    /// file of this Mac shown as Markdown, found by its path.
    func openTab(for url: URL, markdown: Bool = false) -> Tab? {
        guard regularWindow else { return nil }
        let page = Browser.pageKey(url)
        return ([active].compactMap { $0 } + tabs).first { tab in
            if tab.shy || tab.bench || hides(tab) { return false }
            // File URLs delivered by Finder and WebKit can escape the same path differently.
            if markdown { return tab.showsMarkdown && tab.address?.standardizedFileURL.path == url.standardizedFileURL.path }
            return !tab.showsMarkdown && Browser.shows(page: page, in: tab)
        }
    }
}

extension Tab {
    /// To the #section `url` names, when it is another of the page this
    /// tab has (Browser.section): moved in the page, as a click on one of
    /// its own links moves it, and not loaded again, which would leave the
    /// title blank. Asleep, it wakes on that section.
    func goToSection(of url: URL) {
        guard !showsMarkdown, let there = Browser.section(url, from: address) else { return }
        guard let built, !asleep,
              let section = URLComponents(url: there, resolvingAgainstBaseURL: false)?.percentEncodedFragment
        else { return go(to: there) }
        built.callAsyncJavaScript("location.hash = section", arguments: ["section": "#" + section],
                                  in: nil, in: .defaultClient)
    }
}
