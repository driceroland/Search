import SwiftUI

// The address above the page, with the tabs down a side, as Chrome lays it
// out: back, forward and reload before it, the extensions after it, in a
// row of its own across the top of the page. Off unless asked for
// (Settings › Appearance › Window › Always show the address bar, then
// Above the page). The column gives those up while the row has them, so
// each is in one place only: an extension's popup hangs from the one
// button there is (ExtensionSlot).
//
// With the page as a card, the row is inside the card, over the page: the
// card's top (CardHead) rounds above it and the page's own edge is the line
// between the two, so the page and its address read as one thing and the
// window's grey is only the gap around them, not a band across the top.
// Two pages side by side hang under the one head, a card each. Its middle
// is on the lights' line, so it still reads as one title bar with the
// column's top row. Edge to edge it
// has its own ground and is as tall as the column's top row. It stays when
// the column folds away (⌘S), as Chrome's does with no tabs to show; a page
// filling the screen takes it away.

struct Toolbar: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    var ground = RowGround.own
    /// The air at its ends: none over a card it stands beside, whose edges
    /// the row lines up with; inside a card or edge to edge, some.
    var air: CGFloat = 10

    /// The column's top row's height (Metrics.strip).
    static let height: CGFloat = Metrics.strip
    /// Inside the card, from the card's top down, centred on the lights'
    /// line as the column's top row is.
    static let inCard: CGFloat = 2 * (Metrics.strip / 2 - Metrics.cardGap)
    /// Arc's thin row, for Show only the site (or the page's colour) in full screen with the column
    /// folded away: no window buttons and no column row to line up with.
    static let thin: CGFloat = 34
    @MainActor static func rowHeight(_ browser: Browser) -> CGFloat {
        browser.fullScreen && browser.folded && browser.prefs.tintsAddress ? thin : height
    }
    /// The address field: a tab's height, as it is in the column.
    private static let field: CGFloat = 28
    /// The site card under the line's right end, where its button is: the
    /// bar above the page is nearly the window's width, as the row across
    /// the top is (#1967, #2137).
    static let cardAtEnd = true

    /// The Sidebar button (Preferences.foldButton), here only while the
    /// column is folded away and so can't show its own.
    private var foldDoor: Bool { Toolbar.keepsFoldDoor(prefs, folded: browser.folded) }
    static func keepsFoldDoor(_ prefs: Preferences, folded: Bool) -> Bool { prefs.foldButton && folded }
    private var right: Bool { prefs.sidePosition == .right }

    /// Where the row starts from the window's left edge: a gap in, beside or
    /// inside a card.
    private var start: CGFloat { (ground == .own ? 0 : Metrics.cardGap) + air }
    /// The window's buttons at the row's start (Browser.lightsInToolbar),
    /// with the room the tabs across the top leave them. In full screen only
    /// where Search draws its own.
    private var holdsLights: Bool { Toolbar.holdsLights(browser) }
    static func holdsLights(_ browser: Browser) -> Bool {
        browser.lightsInToolbar && (!browser.fullScreen || browser.ownLights)
    }

    var body: some View {
        HStack(spacing: 8) {
            if holdsLights {
                // Title bar around the buttons, as in the column's corner.
                DragStrip()
                    .frame(width: Metrics.lights - 8 - start)
                    .overlay(alignment: .leading) {
                        if browser.ownLights {
                            FullScreenLights(vertical: false).frame(width: Metrics.lights - 8).offset(x: -start)
                        }
                    }
            }
            // The column folded away (⌘S) takes its Sidebar button with it:
            // the row keeps one at its start to bring it back, as Arc's does.
            if foldDoor && !right { FoldDoor(browser: browser, right: false) }
            if prefs.helmDoors > 0 { Helm(browser: browser) }
            AddressLine(browser: browser, height: Toolbar.field, cardAtEnd: Toolbar.cardAtEnd)
                // Its suggestions hang over the page below.
                .zIndex(1)
            ExtensionSlot(browser: browser, edge: .bottom, puzzle: !prefs.hidesExtensionsDoor)
            if foldDoor && right { FoldDoor(browser: browser, right: true) }
        }
        .padding(.horizontal, air)
        .frame(height: ground == .card ? Toolbar.inCard : Toolbar.rowHeight(browser))
        .frame(maxWidth: .infinity)
        // With Show only the site or The address bar in the page's colour,
        // the page's own colour under the row, as Arc's: over the row's
        // ground and its foot's hairline.
        .modifier(PageTint(tab: prefs.tintsAddress ? browser.active : nil,
                           corner: ground == .card ? Metrics.cardRadius : 0))
        // Title bar above and below the row's controls, as the column's top
        // row is: a press there moves the window and a double-click does
        // what the title bar's does. The band the controls sit in is theirs.
        .background(DragStrip(reserved: .greatestFiniteMagnitude, band: 30))
        // At the row's foot: on glass there is no ground to fill the row,
        // and the hairline alone, centred, crossed the buttons halfway up.
        .background(alignment: .bottom) {
            ZStack(alignment: .bottom) {
                // In the card, the card's own ground (CardEdge); on glass
                // the window's shows through (Glass.swift).
                if ground != .card {
                    if browser.homeCanShow {
                        HomeBlend(mix: browser.washMix, atRest: browser.homeBehindChrome) {
                            ground == .frame ? Palette.frame : Palette.ground
                        } home: {
                            Palette.ground.opacity(HomeBackground.chromeTint)
                        }
                    } else if !browser.glassy {
                        ground == .frame ? Palette.frame : Palette.ground
                    }
                    // The space's wash carried on under it, as under the column.
                    if !browser.glassy { SpaceWash(look: browser.chromeWash, mix: browser.washMix) }
                }
                // Under the row, not over it: the suggestions hang across
                // this line and on down over the page. Beside or inside a
                // card, the card's edge is the line.
                if ground == .own { Rectangle().fill(Palette.hairline).frame(height: 1) }
            }
        }
        .environment(\.greys, ground == .frame ? .frame : .white)
    }
}

/// The page's card's top, above the page, under the rows inside it: the
/// card's ground with its top corners round and its edge down the sides,
/// as CardEdge draws the card's. Not along its foot: the page's own edge
/// (the stage's cards) is the line between the rows and the page, so it
/// isn't doubled, and two pages side by side show the window's grey
/// between them under the one head.
struct CardHead: View {
    /// The screen's scale, for a hairline one pixel wide (CardEdge).
    let scale: CGFloat

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: Metrics.cardRadius,
                                           topTrailingRadius: Metrics.cardRadius, style: .continuous)
        let line = 1 / max(scale, 1)
        shape
            .fill(Palette.ground)
            .overlay {
                shape
                    .strokeBorder(Color.primary.opacity(CardEdge.edge), lineWidth: line)
                    .mask(alignment: .top) { Rectangle().padding(.bottom, line) }
            }
            .allowsHitTesting(false)
    }
}

/// The page's own colour under a row above it (Tab.pageColor), with the
/// row's ink light or dark to read on it, as Arc's toolbar is. Nothing
/// without a tab, or for a page with no colour of its own yet.
struct PageTint: ViewModifier {
    let tab: Tab?
    /// The top corners' radius, for a row at the top of a card.
    var corner: CGFloat = 0

    func body(content: Content) -> some View {
        if let tab {
            Tinted(tab: tab, corner: corner) { content }
                .onChange(of: tab.id, initial: true) { tab.refreshPageColor() }
        } else { content }
    }

    private struct Tinted<Row: View>: View {
        @ObservedObject var tab: Tab
        let corner: CGFloat
        @ViewBuilder var row: Row
        /// The window's own look, under a colour that isn't quite opaque.
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            if let color = tab.pageColor {
                let dark = PageTint.dark(color, over: scheme == .dark ? PageTint.darkGround : 1)
                row
                    .environment(\.colorScheme, dark ? .dark : .light)
                    .background {
                        UnevenRoundedRectangle(topLeadingRadius: corner, topTrailingRadius: corner, style: .continuous)
                            .fill(Color(nsColor: color))
                    }
                    // A line at the row's foot even when the page's top is
                    // the same colour, so a bar the page draws at its own top
                    // never reads as part of Search's row.
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(PageTint.edge(dark: dark)).frame(height: 1).allowsHitTesting(false)
                    }
            } else {
                row
            }
        }
    }

    /// The window's ground in Dark (Palette.NS.ground), as a white level.
    static let darkGround: CGFloat = 0.11

    /// The line between the tinted row and the page.
    static func edge(dark: Bool) -> Color {
        dark ? Color.white.opacity(0.2) : Color.black.opacity(0.14)
    }

    /// Light ink reads better than dark on it, by WCAG's contrast ratio, with
    /// a colour that isn't opaque laid over the window's ground (a white level).
    static func dark(_ color: NSColor, over ground: CGFloat = 1) -> Bool {
        guard let c = color.usingColorSpace(.sRGB) else { return false }
        let a = max(0, min(1, c.alphaComponent))
        func linear(_ v: CGFloat) -> CGFloat {
            let v = max(0, min(1, v * a + ground * (1 - a)))
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        let l = 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
        // White's ratio 1.05 / (l + 0.05) beats black's (l + 0.05) / 0.05.
        return (l + 0.05) * (l + 0.05) < 1.05 * 0.05
    }
}
