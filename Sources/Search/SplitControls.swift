import SwiftUI

// Over the page of a split under the pointer, with Settings › Keyboard &
// Mouse › Controls over a page in Split View on: a small capsule at its top
// with what was only in the divider's right-click menu and the Tabs menu.
// Move the page left or right, take it out of the split as a tab of its own,
// or close it; the others stay together. Each button does what its menu item
// does, so the two never disagree.

/// The capsule itself, over the top of one page of a split.
struct SplitPaneControls: View {
    @ObservedObject var browser: Browser
    let tab: Tab
    /// Where the page stands in its split, from the left, of `count`.
    let index: Int
    let count: Int

    var body: some View {
        HStack(spacing: 2) {
            Door(icon: "chevron.left", help: "Move Left") { browser.moveInSplit(tab, by: -1) }
                .disabled(index == 0)
                .opacity(index == 0 ? 0.35 : 1)
            Door(icon: "chevron.right", help: "Move Right") { browser.moveInSplit(tab, by: 1) }
                .disabled(index == count - 1)
                .opacity(index == count - 1 ? 0.35 : 1)
            // Remove from Split View in the tab's menu; of a pair, the same
            // as Separate Split Tabs.
            Door(icon: "rectangle.portrait.and.arrow.right", help: "Remove from Split View") { browser.leaveSplit(tab) }
            // As the row's cross: a grouped page is put away rather than closed.
            Door(icon: "xmark", help: "Close Tab") { browser.close(tab) }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(Capsule(style: .continuous).fill(.regularMaterial))
        .overlay(Capsule(style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }
}

/// With Settings › A toolbar on each page in Split View on and the address
/// above the page, each page of the split on screen has a row of its own,
/// as in Arc: its back, forward and reload, its address, a button to close
/// it and, with Settings › Tabs › Enable minimizing Split Tabs on, one to
/// minimize it (PaneFlight.swift). The one row above the pages
/// gives way to them (ContentView).
struct PaneToolbar: View {
    @ObservedObject var browser: Browser
    let tab: Tab
    /// Each page's own corners, for the row's top two.
    var corner: CGFloat = 0
    /// Along the window's top, in its title bar.
    var atTop = true

    /// The room the stage leaves above each page (PaneStage.paneHead).
    static let height: CGFloat = 40

    var body: some View {
        HStack(spacing: 6) {
            if browser.prefs.helmDoors > 0 { Helm(browser: browser, tab: tab) }
            AddressLine(browser: browser, height: 28, cardAtEnd: true, tab: tab)
                // Its suggestions hang over the page below.
                .zIndex(1)
            HStack(spacing: 2) {
                Door(icon: "xmark", help: "Close Tab") { browser.close(tab) }
                if browser.prefs.minimizesSplitTabs {
                    // The last page on the stage has nothing to make room for.
                    let can = browser.canMinimize(tab)
                    Door(icon: MaximizeMark.minimize, help: "Minimize Tab") { browser.minimizePane(tab) }
                        .disabled(!can)
                        // Gone from here once it is on its way.
                        .opacity(browser.isMinimizing(tab.id) ? 0 : can ? 1 : 0.35)
                        .background { PaneSpot(spots: browser.paneSpots, kind: .button, tab: tab.id) }
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: PaneToolbar.height)
        // With Show only the site, the page's own colour, over the ground
        // and the hairline under it.
        .modifier(PageTint(tab: browser.prefs.tintsAddress ? tab : nil, corner: corner))
        // As behind the one row (Toolbar): the window holds still under the
        // pointer on the row's controls. Without it macOS took a press on
        // their upper part, which lies in the title bar, for the start of a
        // drag of the window, and the button never heard of it.
        .background { if atTop { DragStrip(reserved: .greatestFiniteMagnitude, band: 30) } }
        .background(alignment: .bottom) {
            ZStack(alignment: .bottom) {
                UnevenRoundedRectangle(topLeadingRadius: corner, topTrailingRadius: corner, style: .continuous)
                    .fill(Palette.ground)
                Rectangle().fill(Palette.hairline).frame(height: 1)
            }
        }
        .environment(\.greys, .white)
    }
}

extension Browser {
    /// Each page of the split on screen has its own toolbar (PaneToolbar),
    /// in place of the one row above the page.
    var paneToolbarsShown: Bool {
        prefs.paneToolbars && prefs.toolbar && activeSplit != nil && pageAhead == nil
    }
}
