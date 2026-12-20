import SwiftUI

// The space's colour on the chrome, carried by the fingers. A swipe moved
// the rows between two spaces a frame at a time while the colour stayed the
// last space's, and turned only once the hand let go (SpaceSwipe.glide): the
// rows went from one space to the next, the window jumped. Now the colour
// goes with them: wherever the rows stand between two spaces, the chrome
// wears that much of each, the way it does in the space's own colour once
// they arrive. With profiles in one window, the space past either end is
// another profile's (PeekBeyond), and the colour runs on into it.

/// Two spaces' looks and how far the rows have gone from the one to the
/// other, 0 to 1.
struct Mixing: Equatable {
    let from: SpaceLook?
    let toward: SpaceLook?
    let amount: CGFloat
    /// Whether each space shows the Home background behind the chrome
    /// (Browser.homeBehindChrome) — on a blank tab, with Settings › Themes
    /// asking for it — in place of a ground and a colour.
    var fromHome = false
    var towardHome = false

    /// How much of the Home background lies behind the chrome, 0 to 1.
    var homeShare: Double {
        (1 - Double(amount)) * (fromHome ? 1 : 0) + Double(amount) * (towardHome ? 1 : 0)
    }
}

/// Kept apart from the browser, as the rows' place is (SwipeOffset): only
/// the washes watch it, so a frame of the swipe draws them and nothing else.
@MainActor
final class WashMix: ObservableObject {
    @Published private(set) var now: Mixing?

    func set(_ next: Mixing?) {
        if now != next {
            now = next
        }
    }
}

extension Browser {
    /// The mix for the rows `offset` from their place (the spaceSwipe
    /// setter): between the spaces they stand between, by how far along;
    /// none while they rest in place, or stand somewhere no space lies.
    func mixWash(_ offset: CGFloat) {
        // Gone to another profile's window, this one stays on screen a
        // moment, until that one is drawn (Browser.switchSpace): the look of
        // where it went, Home background and all, not back to its own as
        // the rows are put back.
        if let heading = spaceHeading, !spaces.contains(where: { $0.id == heading }) {
            if let step = [-1, 1].first(where: { beyondPage($0)?.space.id == heading }),
               let there = pageAt(step < 0 ? -1 : spaces.count) {
                return washMix.set(Mixing(
                    from: there.look,
                    toward: there.look,
                    amount: 0,
                    fromHome: there.home,
                    towardHome: there.home
                ))
            }
        }
        let page = SpaceSwipe.page(self)
        guard showsSpaces,
              !makingSpace,
              page > 0,
              abs(offset) >= 0.5,
              let here = spaces.firstIndex(where: { $0.id == spaceID }) else {
            return washMix.set(nil)
        }
        // A space from further along (⌃1–⌃9) is drawn out of its order
        // (mapSlot): the pages there aren't the spaces beside, so no mix.
        if let coming = spaceComing,
           let from = spaces.firstIndex(where: { $0.id == coming }),
           comingSlot != from - here {
            return washMix.set(nil)
        }
        // No further than a stroke can bring (SpaceSwipe.oneAtATime): with
        // the fingers on the rows, the spaces beside the one shown; once
        // they let go, only the spaces the rows go between, so that the
        // little they gave past the one coming in, springing back, is no
        // hint of the one after it.
        let shown = spaceComing.flatMap { id in spaces.firstIndex { $0.id == id } } ?? here
        let range = SpaceSwipe.shared.fingersHold(self) || shown == here
            ? (shown - 1, shown + 1) : (min(here, shown), max(here, shown))
        let at = min(max(CGFloat(here) - offset / page, CGFloat(range.0)), CGFloat(range.1))
        let lower = Int(at.rounded(.down))
        switch (pageAt(lower), pageAt(lower + 1)) {
        case let (from?, toward?):
            let amount = min(1, max(0, at - CGFloat(lower)))
            // Standing on a space, that space alone: not the next at nothing.
            washMix.set(
                amount < 0.0005 ? Mixing(
                    from: from.look,
                    toward: from.look,
                    amount: 0,
                    fromHome: from.home,
                    towardHome: from.home
                )
                    : Mixing(
                        from: from.look,
                        toward: toward.look,
                        amount: amount,
                        fromHome: from.home,
                        towardHome: toward.home
                    )
            )
        // Drawn past the first space or the last, where nothing lies (the
        // rows pulled on past the one they bring, or toward the card for a
        // new space): the space at that end, whole. With no mix there, the
        // wash went back to the space being left, under the new one's rows,
        // for as long as the fingers held them there.
        case let (end?, nil), let (nil, end?):
            washMix.set(Mixing(from: end.look, toward: end.look, amount: 0, fromHome: end.home, towardHome: end.home))
        case (nil, nil):
            washMix.set(nil)
        }
    }

    /// The space whose page lies at `index` in the swipe's order: this
    /// profile's, or past either end another profile's (PeekBeyond).
    private func spaceAt(_ index: Int) -> Space? {
        if spaces.indices.contains(index) {
            return spaces[index]
        }
        if index == -1 {
            return beyondPage(-1)?.space
        }
        if index == spaces.count {
            return beyondPage(1)?.space
        }
        return nil
    }

    /// What the chrome wears on the page at `index`: the space's colour, or
    /// with the Home background behind it (on its blank tab) that alone.
    private func pageAt(_ index: Int) -> (look: SpaceLook?, home: Bool)? {
        guard let space = spaceAt(index) else {
            return nil
        }
        let home: Bool
        if space.id == spaceID {
            home = homeBehindChrome
        } else {
            let row = spaces.indices.contains(index) ? parked[space.id] : beyondPage(index < 0 ? -1 : 1)?.row
            home = homeBehind(row)
        }
        return (home ? nil : space.look, home)
    }

    /// Whether a space not on screen, its row as it stands, would show the
    /// Home background behind the chrome, as homeBehindChrome says of the
    /// one on screen. A row not read yet is taken as a blank tab's.
    private func homeBehind(_ row: Parked?) -> Bool {
        guard homeCanShow else {
            return false
        }
        guard let row, let id = row.active, let tab = row.tabs.first(where: { $0.id == id }) else {
            return true
        }
        return tab.isBlank && !row.splits.contains { $0.tabs.contains(id) }
    }

    /// Whether the Home background can lie behind the chrome at all, on
    /// some space's blank tab: the blend is drawn only then.
    var homeCanShow: Bool {
        prefs.homeThemeBehindSidebar && !glassy && HomeBackground.behind(prefs)
    }

    /// The colour the chrome's washes wear at rest: none where the Home
    /// background lies behind it.
    var chromeWash: SpaceLook? {
        homeBehindChrome ? nil : wash
    }
}

/// The ground under a piece of the chrome, `plain` or with the Home
/// background behind it `home`: one or the other at rest, and while a swipe
/// goes between a space that has it and one that hasn't, as much of each
/// as the rows have gone (Mixing.homeShare). Added, as the washes are
/// (WashCrossfade), so that the two make exactly the one and the other
/// whatever either's strength.
struct HomeBlend<Plain: View, Home: View>: View {
    @ObservedObject var mix: WashMix
    let atRest: Bool
    @ViewBuilder var plain: () -> Plain
    @ViewBuilder var home: () -> Home

    var body: some View {
        let moving = mix.now?.homeShare
        let share = moving ?? (atRest ? 1 : 0)
        ZStack {
            plain().opacity(1 - share)
            // Added only while the one gives way to the other; at rest the
            // one shown is drawn plainly, no blend to go wrong. On macOS 27
            // the added layer came out white at rest, the window's ground
            // under it counted in, and the blank tab, column and strip were
            // all white with Show behind the tabs on (#2448).
            home().opacity(share).blendMode(moving == nil ? .normal : .plusLighter)
        }
        .compositingGroup()
    }
}

/// A wash's layer drawn as the mix has it: the look it would have alone, or
/// while the rows are between two spaces both, so that what shows is that
/// much of the way from the one to the other.
///
/// A wash lies faintly over the ground, and a look can be faint unevenly: a
/// gradient's stops each have their own strength. The second laid over the
/// first, however the first was thinned for it, the first showed through
/// wherever the second was faint — on glass, under a gradient, the space
/// being left stayed in the colour to the end of the stroke and went in a
/// jump as the rows arrived. So the two are added instead, each at its share:
/// `(1 − t)` of the one and `t` of the other, colour and strength alike,
/// exactly, whatever either is. Added among themselves only (the group), not
/// to what lies under the wash. `layer` draws a look at a share (`weight`)
/// of its own strength.
struct WashCrossfade<Layer: View>: View {
    @ObservedObject var mix: WashMix
    let look: SpaceLook?
    @ViewBuilder var layer: (_ look: SpaceLook?, _ weight: Double) -> Layer

    var body: some View {
        // The same two layers at rest too, the second at nothing: drawn one
        // way at rest and another mid-stroke, the wash was made over as a
        // stroke began and as the rows landed, and a gradient faded in anew.
        let now = mix.now
        let t = Double(now?.amount ?? 0)
        // A space with no colour is a look of its own here, nil: going to
        // one, the colour goes. Read as "no mix", the layer fell back to
        // the space on screen's look, and the colour stayed whole to the
        // end of the stroke.
        let from = now.map(\.from) ?? look
        let toward = now.map(\.toward) ?? look
        ZStack {
            layer(from, 1 - t)
            layer(toward, t).blendMode(.plusLighter)
        }
        .compositingGroup()
    }
}
