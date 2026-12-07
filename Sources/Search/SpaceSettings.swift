import SwiftUI

/// Settings › Spaces & Pins: the window's profile's spaces in the order the
/// swipe, ⌃1–⌃9 and the space menu follow, with arrows to move each one.
struct SpaceList: View {
    @ObservedObject var browser: Browser
    /// The space moved last, for a moment: its row lifts as the list settles,
    /// so the eye follows the space rather than the words changing places.
    @State private var moved: UUID?

    var body: some View {
        if browser.spaces.count > 1 {
            ForEach(Array(browser.spaces.enumerated()), id: \.element.id) { index, space in
                Rule()
                row(space, index: index)
                    .zIndex(moved == space.id ? 1 : 0)
            }
            .animation(Motion.settle, value: browser.spaces.map(\.id))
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
                move(space, from: index, by: step)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Palette.wash)
                .padding(.horizontal, 6)
                .opacity(moved == space.id ? 1 : 0)
        }
        .scaleEffect(moved == space.id ? 1.008 : 1)
        .shadow(color: .black.opacity(moved == space.id ? 0.07 : 0), radius: 6, y: 2)
        .animation(Motion.quick, value: moved)
    }

    /// The arrow's move: the row slides to its new place, and stays lit for
    /// a moment so the space that moved is the one the eye follows.
    private func move(_ space: Space, from index: Int, by step: Int) {
        withAnimation(Motion.settle) {
            moved = space.id
            browser.moveSpace(space.id, to: index + step)
        }
        let lit = space.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard moved == lit else { return }
            withAnimation(Motion.quick) { moved = nil }
        }
    }
}
