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
    /// Arc's thin row, for Show only the site in full screen with the column
    /// folded away: no window buttons and no column row to line up with.
    static let thin: CGFloat = 34
    @MainActor static func rowHeight(_ browser: Browser) -> CGFloat {
        browser.fullScreen && browser.folded && browser.prefs.siteOnlyAddress ? thin : height
    }
    /// The address field: a tab's height, as it is in the column.
    private static let field: CGFloat = 28
    /// The site card under the line's right end, where its button is: the
    /// bar above the page is nearly the window's width, as the row across
    /// the top is (#1967, #2137).
    static let cardAtEnd = true

    /// The Sidebar button (Preferences.foldButton), here only while the
    /// column is folded away and so can't show its own.
    private var foldDoor: Bool {
        Toolbar.keepsFoldDoor(prefs, folded: browser.folded)
    }
    static func keepsFoldDoor(_ prefs: Preferences, folded: Bool) -> Bool {
        prefs.foldButton && folded
    }
    private var right: Bool {
        prefs.sidePosition == .right
    }

    var body: some View {
        HStack(spacing: 8) {
            // The column folded away (⌘S) takes its Sidebar button with it:
            // the row keeps one at its start to bring it back, as Arc's does.
            if foldDoor && !right {
                FoldDoor(browser: browser, right: false)
            }
            if prefs.helmDoors > 0 {
                Helm(browser: browser)
            }
            AddressLine(browser: browser, height: Toolbar.field, cardAtEnd: Toolbar.cardAtEnd)
                // Its suggestions hang over the page below.
                .zIndex(1)
            ExtensionSlot(browser: browser, edge: .bottom, puzzle: !prefs.hidesExtensionsDoor)
            if foldDoor && right {
                FoldDoor(browser: browser, right: true)
            }
        }
        .padding(.horizontal, air)
        .frame(height: ground == .card ? Toolbar.inCard : Toolbar.rowHeight(browser))
        .frame(maxWidth: .infinity)
        // With Show only the site, the page's own colour under the row, as
        // Arc's: over the row's ground and its foot's hairline.
        .modifier(
            PageTint(
                tab: prefs.siteOnlyAddress ? browser.active : nil,
                corner: ground == .card ? Metrics.cardRadius : 0
            )
        )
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
                    if !browser.glassy {
                        SpaceWash(look: browser.chromeWash, mix: browser.washMix)
                    }
                }
                // Under the row, not over it: the suggestions hang across
                // this line and on down over the page. Beside or inside a
                // card, the card's edge is the line.
                if ground == .own {
                    Rectangle().fill(Palette.hairline).frame(height: 1)
                }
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
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: Metrics.cardRadius,
            topTrailingRadius: Metrics.cardRadius,
            style: .continuous
        )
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
        } else {
            content
        }
    }

    private struct Tinted<Row: View>: View {
        @ObservedObject var tab: Tab
        let corner: CGFloat
        @ViewBuilder var row: Row

        var body: some View {
            if let color = tab.pageColor {
                row
                    .environment(\.colorScheme, PageTint.dark(color) ? .dark : .light)
                    .background {
                        UnevenRoundedRectangle(topLeadingRadius: corner, topTrailingRadius: corner, style: .continuous)
                            .fill(Color(nsColor: color))
                    }
            } else {
                row
            }
        }
    }

    /// Dark enough for light ink: under half its luminance.
    static func dark(_ color: NSColor) -> Bool {
        guard let c = color.usingColorSpace(.sRGB) else {
            return false
        }
        return 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent < 0.5
    }
}
