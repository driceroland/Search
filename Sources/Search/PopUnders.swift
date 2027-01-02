import Foundation

// Pop-unders (#2025): on some streaming and download sites, the first click
// anywhere on the page, on the video or on nothing at all, opens an ad for
// another site in a new tab. It comes with a real click, and it is that
// click's one window, so the pop-up rule lets it through, as Safari's and
// Chrome's do. The blocker's lists miss it: these networks serve from fresh
// domains every few days. Wrapping the page's window.open doesn't hold
// either; the scripts check it is native, then go through an empty
// iframe's window.open, or post a form to _blank.
//
// So the question is asked where every new tab is made (Browser's
// createWebViewWith), and asked of what was pressed: a tab for another
// site, opened by a press of the mouse that wasn't on a link to that site,
// is refused, and shows in the tab's sign as a refused pop-up does, with
// Open and Always Allow (BlockedPopups.swift).
//
// The link under the press comes from PopupGestureRelay's listener, in
// Search's world, which the page can't see or remove.
//
// Left alone: a window opened with a size (sign in with Google or Apple,
// payment and share windows open that way); anything on the page's own
// site or the asking frame's; the site of the link that was pressed; a key
// or a menu item rather than a press; a page you allowed pop-ups from.
//
// A button is left alone too (ideas 2503, 2227): a hosting dashboard's "Log
// in to your site", a bill's "Pay now", open another site from a script,
// often once a server has answered, and no link says so. The listener says
// whether the press was on one a person could see and read: a button, a
// submit, a role of button, link, menu item or option, a link to nowhere
// (href="#"); with words or a named picture on it, no bigger than a button,
// not over a video or a frame. A press on a button whose form posts to a new
// window, or on an address written out (Gmail's "Go to link:"), counts as on
// a link to that site. A page that has already tried a pop-under, from a
// press on nothing of the kind, loses this for its site in that tab: its
// buttons open ads as well.
//
// On wherever Block Ads and Trackers is: off with it in Settings, and off
// on a site it is paused for, so a site this gets wrong has a way back.

enum PopUnders {
    /// Whether pop-unders are refused on this page: the blocker is on, and
    /// not paused for the page's site.
    @MainActor static func on(for page: URL?) -> Bool {
        Shield.shared.enabled && !Shield.shared.isPaused(on: page?.host())
    }

    /// Whether a new tab a page asks for on a press of the mouse is a
    /// pop-under: a web page on another site than the page's, the asking
    /// frame's and the pressed link's, in a window with no size, and not a
    /// button's, unless the site already `tried` one.
    static func refuses(target: URL?, page: URL?, frameScheme: String, frameHost: String,
                        link: URL?, sized: Bool, button: Bool = false, tried: Bool = false) -> Bool {
        guard !sized, !button || tried, let site = BlockedPopups.site(of: BlockedPopups.openable(target)) else { return false }
        let own = [
            BlockedPopups.site(of: page),
            BlockedPopups.site(scheme: frameScheme, host: frameHost),
            BlockedPopups.site(of: link),
        ]
        return !own.contains(site)
    }
}
