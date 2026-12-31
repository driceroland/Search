import SwiftUI

/// Settings › Spaces & Pins: the window's profile's spaces in the order the
/// swipe, ⌃1–⌃9 and the space menu follow, with arrows to move each one and
/// a handle to carry it.
struct SpaceList: View {
    @ObservedObject var browser: Browser
    @State private var dragging: UUID?

    var body: some View {
        if browser.spaces.count > 1 {
            VStack(spacing: 0) {
                ForEach(browser.spaces) { space in
                    SpaceRow(space: space, index: index(of: space), count: browser.spaces.count,
                             dragging: $dragging, move: { step in
                        withAnimation(Motion.settle) {
                            browser.moveSpace(space.id, to: index(of: space) + step)
                        }
                    }, delete: { browser.askDeleteSpace(space) })
                    .onDrop(of: [.text], delegate: SpaceOrderDrop(browser: browser, target: space.id,
                                                                  dragging: $dragging))
                }
            }
            .animation(Motion.settle, value: browser.spaces.map(\.id))
        }
    }

    private func index(of space: Space) -> Int {
        browser.spaces.firstIndex { $0.id == space.id } ?? 0
    }
}

/// One space in the list: its icon, name and sign-ins, the arrows to move it
/// and the handle to carry it. One view per space, so a change of order moves
/// the row.
private struct SpaceRow: View {
    let space: Space
    let index: Int
    let count: Int
    @Binding var dragging: UUID?
    let move: (Int) -> Void
    let delete: () -> Void
    @State private var hovering = false
    @State private var overDelete = false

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
                handle
                Button(action: delete) {
                    Image(systemName: "trash")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(overDelete ? Palette.ink : Palette.muted)
                        .frame(width: 24, height: 24)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(overDelete ? Palette.hover : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { overDelete = $0 }
                .animation(Motion.quick, value: overDelete)
                .help("Delete “\(space.name)”…")
                .accessibilityLabel("Delete \(space.name)")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        }
    }

    /// Carried up or down the list; the rows it passes make room as it comes.
    /// Two columns of three dots, as a grip handle: SF Symbols has no 2×3.
    private var handle: some View {
        HStack(spacing: 3) {
            ForEach(0..<2, id: \.self) { _ in
                VStack(spacing: 2.5) {
                    ForEach(0..<3, id: \.self) { _ in
                        Circle()
                            .fill(hovering ? Palette.ink.opacity(0.75) : Palette.muted)
                            .frame(width: 2.5, height: 2.5)
                    }
                }
            }
        }
        .frame(width: 24, height: 24)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(hovering ? Palette.hover : .clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
        .help("Drag to reorder")
        .accessibilityLabel("Reorder \(space.name)")
        .onDrag {
            dragging = space.id
            return NSItemProvider(object: space.id.uuidString as NSString)
        } preview: {
            HStack(spacing: 8) {
                Image(systemName: space.symbol)
                    .foregroundStyle(space.tint ?? Palette.muted)
                Text(space.name)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Palette.ground, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
        }
    }
}

/// A space carried over another takes its place as it comes, as a tab
/// carried over another row does.
private struct SpaceOrderDrop: DropDelegate {
    let browser: Browser
    let target: UUID
    @Binding var dragging: UUID?

    func dropEntered(info: DropInfo) {
        guard let dragging, dragging != target,
              let to = browser.spaces.firstIndex(where: { $0.id == target }) else { return }
        withAnimation(Motion.settle) {
            browser.moveSpace(dragging, to: to)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: dragging == nil ? .forbidden : .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        withAnimation(Motion.quick) { dragging = nil }
        return true
    }
}
