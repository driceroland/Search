import SwiftUI

/// Settings › Spaces & Pins: the window's profile's spaces in the order the
/// swipe, ⌃1–⌃9 and the space menu follow, with arrows to move each one.
struct SpaceList: View {
    @ObservedObject var browser: Browser

    var body: some View {
        if browser.spaces.count > 1 {
            VStack(spacing: 0) {
                ForEach(browser.spaces) { space in
                    SpaceRow(space: space, index: index(of: space), count: browser.spaces.count) { step in
                        withAnimation(Motion.settle) {
                            browser.moveSpace(space.id, to: index(of: space) + step)
                        }
                    }
                }
            }
            .animation(Motion.settle, value: browser.spaces.map(\.id))
        }
    }

    private func index(of space: Space) -> Int {
        browser.spaces.firstIndex { $0.id == space.id } ?? 0
    }
}

/// One space in the list: its icon, name and sign-ins, with the arrows to
/// move it. One view per space, so a change of order moves the row.
private struct SpaceRow: View {
    let space: Space
    let index: Int
    let count: Int
    let move: (Int) -> Void

    var body: some View {
        VStack(spacing: 0) {
            Rule()
            HStack(spacing: 12) {
                Image(systemName: space.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(space.tint ?? Palette.muted)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 3) {
                    Text(space.name)
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.ink)
                    Text(Spaces.ownsStore(space.id)
                         ? "Signed out, with its own cookies"
                         : "Signed in with your other spaces")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                }
                Spacer(minLength: 8)
                OrderButtons(name: space.name, index: index, count: count, move: move)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        }
    }
}
