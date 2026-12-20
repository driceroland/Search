import AppKit

// Windows without pins: Settings › Tabs › Windows, off unless asked for.
// In Arc a tab dragged out to the other screen opens a clean window: its own
// open tabs, and none of the pinned ones the first window has. Here every
// window has always shown the space's pins, so the second window came up
// with the same squares and rows as the first, over one lonely tab.
//
// With the switch on, a window a tab is dragged out to, or that Move to New
// Window makes, leaves its pins out. Window › Hide Pins in This Window, and
// the column's own menu, do the same for any window, the first one too, and
// Show Pins puts them back. Each window's choice is written down with it
// (windows.json), as its fold is, and comes back at the next launch and
// with ⇧⌘T.
//
// The rest of the column's furniture goes with them (SideBar.bare): the
// foot's spaces, bookmarks and downloads, the doors that go up by the
// lights instead, and the bookmarks bar. What stays is a window's worth:
// back, forward and reload, the address, the space's name over its tabs,
// the open tabs, New tab, and the extensions, which some pages can't do
// without: at the foot alone, or by the address when Settings puts them
// there, as in any window.
// Spaces still change with a swipe or ⌃1–⌃9, and the menus have the rest.
//
// The pins aren't gone from the window, only from sight: its row still holds
// them, as every window's does, so they stay the space's, synced, in their
// folders and their order, and come back where they were with Show Pins.
// What would take you to one the window leaves out goes elsewhere instead:
// ⌘1–⌘9 and ⌃Tab count past them, a pin's site typed or picked opens in a
// tab of its own, or in a window that shows it, and with Move the page to
// the window you're using on, such a window neither takes a pin's page nor
// holds one for the others. A pin in front when they go, or the one a
// space comes back on, gives way to the open tab looked at last, or a new
// one, as putting a pin down does.
//
// The private window and the small window keep no pins and are left alone;
// a pop-up never shows them.

extension Browser {
    /// Pins left out now: asked for, in a window of your tabs.
    var hidesPins: Bool {
        pinless && regularWindow
    }

    /// A pin this window leaves out.
    func hides(_ tab: Tab) -> Bool {
        hidesPins && tab.pin != nil
    }

    /// The row as the strip across the top draws it: displayedTabs, less
    /// the pins it leaves out. Only for drawing: the row itself keeps them.
    var drawnTabs: [Tab] {
        hidesPins ? displayedTabs.filter { $0.pin == nil } : displayedTabs
    }

    /// Whether Window and the column's menu offer Show or Hide Pins: only
    /// with the switch on, or in a window already without them.
    var offersPinless: Bool {
        prefs.tabsOutPinless || pinless
    }

    /// As Window and the column's menu say it.
    var pinlessTitle: String {
        Browser.pinlessTitle(pinless)
    }

    static func pinlessTitle(_ pinless: Bool) -> String {
        pinless ? "Show Pins in This Window" : "Hide Pins in This Window"
    }

    /// Show or Hide Pins in This Window.
    func togglePinless() {
        guard regularWindow else {
            return
        }
        pinless.toggle()
    }

    /// The window a tab dragged out, or Move to New Window, opens: in this
    /// window's space, and without pins when Settings says so.
    func newWindowRecord() -> WindowRecord {
        var record = WindowRecord(space: spaceID)
        if prefs.tabsOutPinless, regularWindow {
            record.pinless = true
        }
        return record
    }

    /// A pin in front of a window that leaves them out: the open tab looked
    /// at last instead, or a new one, as putting a pin down leaves it
    /// (see leave). Its page isn't closed: it is still the pin's.
    func leaveHiddenPin() {
        guard hidesPins, let here = active, here.pin != nil else {
            return
        }
        let open = tabs.filter { !hides($0) && standsInRow($0) }
        if let back = open.max(by: { $0.touched < $1.touched }) {
            select(back)
        } else {
            newTab()
        }
    }
}
