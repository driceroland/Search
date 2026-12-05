import AppKit
import QuickLookThumbnailing
import SwiftUI

// Arc's downloads in the column: rest the pointer on the column's foot and
// the last few downloads rise above it, each with a picture of the file, its
// name and how long ago. A click opens it, a drag takes the file out, and the
// pointer leaving the foot and the list puts them away again.

@MainActor
final class ShelfHover: ObservableObject {
    static let shared = ShelfHover()
    @Published private(set) var open = false
    private var overFoot = false
    private var overShelf = false
    private var closing: DispatchWorkItem?

    func foot(_ over: Bool) { overFoot = over; settle() }
    func shelf(_ over: Bool) { overShelf = over; settle() }

    private func settle() {
        closing?.cancel()
        if overFoot || overShelf {
            if !open { withAnimation(Motion.settle) { open = true } }
        } else {
            // A moment's grace, so crossing the gap between the foot and the
            // list doesn't shut it.
            let work = DispatchWorkItem { [weak self] in
                guard let self, !self.overFoot, !self.overShelf else { return }
                withAnimation(Motion.settle) { self.open = false }
            }
            closing = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        }
    }
}

struct DownloadsShelf: View {
    @ObservedObject var loot: Loot
    var browser: Browser? = nil
    @ObservedObject private var hover = ShelfHover.shared
    static let most = 4
    static let recent: TimeInterval = 7 * 24 * 3600

    private var shown: [Keep] {
        let cutoff = Date().addingTimeInterval(-Self.recent)
        return Array(loot.kept.filter { $0.date >= cutoff && $0.stillThere }
            .sorted { $0.date > $1.date }.prefix(Self.most))
    }

    var body: some View {
        let keeps = shown
        VStack(spacing: 2) {
            if hover.open && !keeps.isEmpty {
                ForEach(keeps) { keep in
                    ShelfRow(loot: loot, keep: keep)
                        .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                                removal: .opacity))
                }
                if let browser {
                    Button { LibraryState.shared.toggle(browser, to: .downloads) } label: {
                        Text("View Library").font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity).frame(height: 28)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.85)))
                            .foregroundStyle(Color.black.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 6).padding(.top, 2)
                    .transition(.opacity)
                }
            }
        }
        .padding(.horizontal, 6)
        .padding(.bottom, hover.open && !keeps.isEmpty ? 6 : 0)
        .onHover { hover.shelf($0) }
    }
}

private struct ShelfRow: View {
    @Environment(\.greys) private var greys
    let loot: Loot
    let keep: Keep
    @State private var hovering = false
    @State private var picture: NSImage?

    private var ink: Color { greys.bold ? .white : Palette.ink }
    private var quiet: Color { greys.bold ? .white.opacity(0.7) : Palette.muted }

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let picture {
                    Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: keep.path)).resizable().aspectRatio(contentMode: .fit)
                }
            }
            .frame(width: 40, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(keep.name)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(keep.date, format: .relative(presentation: .named))
                    .font(.system(size: 11))
                    .foregroundStyle(quiet)
            }
            Spacer(minLength: 0)
            if hovering {
                Button { loot.reveal(keep) } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ink)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(greys.bold ? Color.white.opacity(0.22) : Palette.ink.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help("Show in Finder")
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(hovering ? (greys.bold ? Color.white.opacity(0.22) : greys.hover) : .clear)
        )
        .scaleEffect(hovering ? 1.01 : 1)
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onTapGesture { loot.open(keep) }
        .onDrag { keep.dragged ?? NSItemProvider() }
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
        .help(keep.name)
        .task(id: keep.path) { picture = await Self.thumbnail(keep.url) }
    }

    private static func thumbnail(_ url: URL) async -> NSImage? {
        await Thumbs.of(url, side: 40)
    }
}
