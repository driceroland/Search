import SwiftUI

/// Settings › Spaces & Pins: the window's profile's spaces in the order the
/// swipe, ⌃1–⌃9 and the space menu follow, with arrows to move each one.
struct SpaceList: View {
    @ObservedObject var browser: Browser

    var body: some View {
        if browser.spaces.count > 1 {
            ForEach(Array(browser.spaces.enumerated()), id: \.element.id) { index, space in
                Rule()
                row(space, index: index)
            }
        }
    }

    private func row(_ space: Space, index: Int) -> some View {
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
            OrderButtons(name: space.name, index: index, count: browser.spaces.count) { step in
                withAnimation(Motion.settle) {
                    browser.moveSpace(space.id, to: index + step)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}
