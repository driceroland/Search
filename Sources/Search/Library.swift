import AppKit
import Quartz
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

// Arc's Library, over the column: a rail of places down the left (Media,
// Downloads, Spaces, Archived Tabs) and the place beside it, on the space's
// own colour. The books button at the column's foot opens it; Exit Library,
// Escape or the button again puts it away.

@MainActor
final class LibraryState: ObservableObject {
    static let shared = LibraryState()
    enum Place: String, CaseIterable { case media, downloads, bookmarks, spaces, archive }
    @Published var openIn: ObjectIdentifier?
    @Published var place: Place = .media
    @Published var sharing = false
    /// Opened from the downloads or bookmarks button: a quick look, put
    /// away as soon as the pointer leaves it. The Library's own button opens
    /// it to stay.
    @Published var transient = false
    private var leaving: DispatchWorkItem?

    /// The pointer over the Library or off it: off a quick look, it folds
    /// away a moment later, unless the pointer comes back first.
    func hover(_ inside: Bool) {
        leaving?.cancel()
        guard transient, !inside, openIn != nil, !sharing else { return }
        let work = DispatchWorkItem { [weak self] in self?.close() }
        leaving = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    func isOpen(_ browser: Browser) -> Bool { openIn == ObjectIdentifier(browser) }
    func toggle(_ browser: Browser, to place: Place? = nil, transient: Bool = false) {
        leaving?.cancel()
        self.transient = transient
        withAnimation(.spring(response: 0.2, dampingFraction: 0.9)) {
            if isOpen(browser), place == nil || place == self.place { openIn = nil }
            else { openIn = ObjectIdentifier(browser); if let place { self.place = place } }
        }
    }
    func close() {
        leaving?.cancel()
        withAnimation(.spring(response: 0.18, dampingFraction: 1)) { openIn = nil; sharing = false }
    }
}

struct LibraryDoor: View {
    let browser: Browser
    var body: some View {
        Door(icon: "books.vertical", help: "Library: media, downloads, spaces and archived tabs") {
            LibraryState.shared.toggle(browser)
        }
    }
}

struct LibraryView: View {
    @ObservedObject var browser: Browser
    @ObservedObject var loot: Loot
    @ObservedObject var archive: Archive
    @ObservedObject private var state = LibraryState.shared
    @State private var hunt = ""
    @State private var folderFiles: [LibraryFile] = []

    static let width: CGFloat = 440

    var body: some View {
        HStack(spacing: 0) {
            rail
            VStack(spacing: 0) {
                header
                ScrollView {
                    content
                        .padding(.horizontal, 10)
                        .padding(.bottom, 14)
                }
            }
        }
        .background {
            ZStack {
                Palette.frame
                SpaceWash(look: browser.wash)
            }
        }
        .environment(\.greys, browser.boldGround ? .bold : .frame)
        .onExitCommand { state.close() }
        .task(id: loot.kept.count) { folderFiles = await LibraryFile.scan(browser.downloadsFolder, kept: loot.kept) }
    }

    private var bold: Bool { browser.boldGround }
    private var ink: Color { bold ? .white : Palette.ink }
    private var quiet: Color { bold ? .white.opacity(0.72) : Palette.muted }

    // MARK: rail

    private var rail: some View {
        VStack(spacing: 6) {
            Color.clear.frame(height: 46)
            railItem(.media, "photo.on.rectangle", "Media")
            railItem(.downloads, "arrow.down.circle", "Downloads")
            railItem(.bookmarks, "bookmark", "Bookmarks")
            railItem(.spaces, "square.on.square", "Spaces")
            railItem(.archive, "archivebox", "Archived Tabs")
            Spacer()
            // As Arc's foot: back out on the left, the gift on the right.
            HStack {
                Button { state.close() } label: {
                    Image(systemName: "arrow.left").font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ink).frame(width: 32, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Exit Library")
                Spacer()
                Button { withAnimation(Motion.settle) { state.sharing = true } } label: {
                    Image(systemName: "gift").font(.system(size: 14, weight: .medium))
                        .foregroundStyle(ink.opacity(0.85)).frame(width: 32, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Share Search with a friend")
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 12)
        }
        .frame(width: 96)
    }

    private func railItem(_ place: LibraryState.Place, _ symbol: String, _ name: String) -> some View {
        RailItem(on: state.place == place, symbol: symbol, name: name, ink: ink, bold: bold) {
            withAnimation(Motion.settle) { state.place = place }
        }
    }

    // MARK: header

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(quiet)
            TextField(prompt, text: $hunt)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(ink)
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(bold ? Color.white.opacity(0.2) : Palette.ink.opacity(0.06)))
        .padding(.horizontal, 10)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    private var prompt: String {
        switch state.place {
        case .media: return "Search Media…"
        case .downloads: return "Search Downloads…"
        case .bookmarks: return "Search Bookmarks…"
        case .spaces: return "Search Spaces…"
        case .archive: return "Search Archive…"
        }
    }

    private func matches(_ text: String) -> Bool {
        hunt.isEmpty || text.localizedCaseInsensitiveContains(hunt)
    }

    // MARK: places

    @ViewBuilder
    private var content: some View {
        switch state.place {
        case .media: media
        case .downloads: downloads
        case .bookmarks:
            // The bookmarks' own list, inside the Library rather than hung
            // off the button over the page.
            BookmarksDropdown(browser: browser, bookmarks: browser.bookmarks)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .spaces: spaces
        case .archive: archived
        }
    }

    private var media: some View {
        let files = folderFiles.filter { $0.isMedia && matches($0.name) }
        return Group {
            if files.isEmpty { empty("No pictures or videos downloaded yet") }
            else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(files) { file in MediaTile(file: file, ink: ink, bold: bold) }
                }
            }
        }
    }

    private var downloads: some View {
        let files = folderFiles.filter { matches($0.name) }
        return LazyVStack(alignment: .leading, spacing: 2) {
            if files.isEmpty { empty("Nothing downloaded yet") }
            ForEach(grouped(files, by: \.date), id: \.0) { day, items in
                sectionTitle(day)
                ForEach(items) { file in FileRow(file: file, ink: ink, quiet: quiet, bold: bold) }
            }
        }
    }

    private var spaces: some View {
        LazyVStack(alignment: .leading, spacing: 4) {
            ForEach(browser.spaces.filter { matches($0.name) }, id: \.id) { space in
                SpaceLibraryRow(name: space.name, symbol: space.symbol, tint: space.tint,
                                current: space.id == browser.spaceID, ink: ink, bold: bold) {
                    browser.goToSpace(space.id)
                    state.close()
                }
            }
        }
    }

    private var archived: some View {
        let tabs = archive.listed(matching: hunt)
        return LazyVStack(alignment: .leading, spacing: 2) {
            if tabs.isEmpty { empty("No archived tabs") }
            ForEach(grouped(tabs, by: \.closed), id: \.0) { day, items in
                sectionTitle(day)
                ForEach(items) { tab in
                    ArchivedRow(tab: tab, ink: ink, quiet: quiet, bold: bold) {
                        _ = browser.open(tab.url, foreground: true)
                        state.close()
                    }
                }
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(quiet)
            .padding(.top, 12).padding(.bottom, 4).padding(.leading, 6)
    }

    private func empty(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(quiet)
            .frame(maxWidth: .infinity).padding(.top, 40)
    }

    private func grouped<T>(_ items: [T], by date: KeyPath<T, Date>) -> [(String, [T])] {
        var out: [(String, [T])] = []
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        for item in items {
            let d = item[keyPath: date]
            let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: d),
                                                       to: Calendar.current.startOfDay(for: Date())).day ?? 0
            let label = days == 0 ? "Today" : days == 1 ? "Yesterday" : days < 7 ? "\(days) days ago"
                : days < 14 ? "1 week ago" : days < 31 ? "\(days / 7) weeks ago" : "Older"
            if out.last?.0 == label { out[out.count - 1].1.append(item) } else { out.append((label, [item])) }
        }
        return out
    }
}

// MARK: - files

struct LibraryFile: Identifiable, Hashable {
    let url: URL
    let date: Date
    var id: String { url.path }
    var name: String { url.lastPathComponent }
    var isMedia: Bool {
        guard let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return false }
        return type.conforms(to: .image) || type.conforms(to: .movie) || type.conforms(to: .audiovisualContent)
    }

    /// Search's own downloads, then the rest of the Downloads folder, newest first.
    static func scan(_ folder: URL, kept: [Keep]) async -> [LibraryFile] {
        let keptPaths = kept.map(\.path)
        return await Task.detached(priority: .userInitiated) {
            var seen = Set<String>()
            var out: [LibraryFile] = []
            let fm = FileManager.default
            for path in keptPaths where fm.fileExists(atPath: path) && seen.insert(path).inserted {
                let url = URL(fileURLWithPath: path)
                let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                out.append(LibraryFile(url: url, date: date))
            }
            let found = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .addedToDirectoryDateKey],
                                                     options: [.skipsHiddenFiles])) ?? []
            for url in found where seen.insert(url.path).inserted {
                let v = try? url.resourceValues(forKeys: [.addedToDirectoryDateKey, .contentModificationDateKey])
                out.append(LibraryFile(url: url, date: v?.addedToDirectoryDate ?? v?.contentModificationDate ?? .distantPast))
            }
            return Array(out.sorted { $0.date > $1.date }.prefix(300))
        }.value
    }
}

@MainActor
enum Thumbs {
    /// Pictures made, kept while memory allows: a cache, not a dictionary,
    /// so a long Downloads folder's 300 pictures (a megabyte each at the
    /// Media grid's size) are let go under pressure and past the limit.
    private static let made: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 150
        cache.totalCostLimit = 64 << 20
        return cache
    }()
    static func of(_ url: URL, side: CGFloat) async -> NSImage? {
        let key = "\(url.path)|\(Int(side))" as NSString
        if let done = made.object(forKey: key) { return done }
        let ask = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: side, height: side), scale: 2,
                                               representationTypes: .thumbnail)
        guard let got = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: ask) else { return nil }
        let pixels = got.cgImage.width * got.cgImage.height * 4
        made.setObject(got.nsImage, forKey: key, cost: pixels)
        return got.nsImage
    }
}

private struct Thumb: View {
    let url: URL
    let side: CGFloat
    var fill = true
    @State private var picture: NSImage?
    var body: some View {
        Group {
            if let picture { Image(nsImage: picture).resizable().aspectRatio(contentMode: fill ? .fill : .fit) }
            else { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().aspectRatio(contentMode: .fit).padding(side * 0.12) }
        }
        .task(id: url) { picture = await Thumbs.of(url, side: side) }
    }
}

private struct MediaTile: View {
    let file: LibraryFile
    let ink: Color
    let bold: Bool
    @State private var hovering = false

    private var video: Bool {
        UTType(filenameExtension: file.url.pathExtension.lowercased())?.conforms(to: .movie) ?? false
    }

    var body: some View {
        // As Arc's: the picture whole, not cropped, on a cell of its own,
        // and a video's play mark in the middle of it.
        Thumb(url: file.url, side: 240, fill: false)
            .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
            .overlay {
                if video {
                    Image(systemName: "play.fill").font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.4), radius: 3)
                }
            }
            .padding(12)
            .frame(minWidth: 0, maxWidth: .infinity)
            .aspectRatio(1, contentMode: .fit)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(hovering ? (bold ? 0.24 : 0.5) : (bold ? 0.1 : 0.3))))
            .overlay(alignment: .bottom) {
                if hovering {
                    Text(file.name).font(.system(size: 10.5, weight: .medium)).foregroundStyle(ink)
                        .lineLimit(1).truncationMode(.middle)
                        .padding(.horizontal, 8).padding(.bottom, 3)
                        .transition(.opacity)
                }
            }
            .scaleEffect(hovering ? 1.03 : 1)
            .contentShape(Rectangle())
            .onTapGesture { NSWorkspace.shared.open(file.url) }
            .onDrag { NSItemProvider(object: file.url as NSURL) }
            .contextMenu {
                Button("Open") { NSWorkspace.shared.open(file.url) }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
                Button("Quick Look") { QuickPeek.show(file.url) }
            }
            .onHover { hovering = $0 }
            .animation(Motion.quick, value: hovering)
            .help(file.name)
    }
}

private struct FileRow: View {
    let file: LibraryFile
    let ink: Color
    let quiet: Color
    let bold: Bool
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Thumb(url: file.url, side: 80)
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .shadow(color: .black.opacity(0.15), radius: 1.5, y: 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(file.name).font(.system(size: 13, weight: .medium)).foregroundStyle(ink)
                    .lineLimit(1).truncationMode(.middle)
                Text(file.date, format: .relative(presentation: .named)).font(.system(size: 11)).foregroundStyle(quiet)
            }
            Spacer(minLength: 0)
            if hovering {
                HStack(spacing: 4) {
                    action("eye", "Quick Look") { QuickPeek.show(file.url) }
                    action("magnifyingglass", "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
                }
                .transition(.scale(scale: 0.7).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(hovering ? (bold ? Color.white.opacity(0.22) : Palette.ink.opacity(0.06)) : .clear))
        .contentShape(Rectangle())
        .onTapGesture { NSWorkspace.shared.open(file.url) }
        .onDrag { NSItemProvider(object: file.url as NSURL) }
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
    }

    private func action(_ symbol: String, _ help: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(ink)
                .frame(width: 26, height: 26)
                .background(Circle().fill(bold ? Color.white.opacity(0.22) : Palette.ink.opacity(0.08)))
        }
        .buttonStyle(.plain).help(help)
    }
}

private struct ArchivedRow: View {
    let tab: Archived
    let ink: Color
    let quiet: Color
    let bold: Bool
    let act: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let icon = Favicons.shared.cached(for: tab.url) { Image(nsImage: icon).resizable() }
                else { Image(systemName: "globe").resizable().foregroundStyle(quiet) }
            }
            .frame(width: 16, height: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(tab.label).font(.system(size: 13, weight: .medium)).foregroundStyle(ink).lineLimit(1)
                Text(tab.site).font(.system(size: 11)).foregroundStyle(quiet).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(hovering ? (bold ? Color.white.opacity(0.22) : Palette.ink.opacity(0.06)) : .clear))
        .contentShape(Rectangle())
        .onTapGesture(perform: act)
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
    }
}

private struct SpaceLibraryRow: View {
    let name: String
    let symbol: String
    let tint: Color?
    let current: Bool
    let ink: Color
    let bold: Bool
    let act: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(tint ?? Color.gray))
            Text(name).font(.system(size: 14, weight: current ? .semibold : .medium)).foregroundStyle(ink)
            Spacer()
            if current { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(ink) }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(hovering || current ? (bold ? Color.white.opacity(current ? 0.3 : 0.2) : Palette.ink.opacity(0.06)) : .clear))
        .contentShape(Rectangle())
        .onTapGesture(perform: act)
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
    }
}

private struct RailItem: View {
    let on: Bool
    let symbol: String
    let name: String
    let ink: Color
    let bold: Bool
    let act: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: act) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 19, weight: .regular))
                Text(name).font(.system(size: 11, weight: .semibold)).multilineTextAlignment(.center)
            }
            .foregroundStyle(ink.opacity(on || hovering ? 1 : 0.75))
            .frame(width: 88, height: 76)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(on ? (bold ? Color.white.opacity(0.28) : Palette.ink.opacity(0.1))
                      : hovering ? (bold ? Color.white.opacity(0.14) : Palette.ink.opacity(0.05)) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
        .animation(Motion.settle, value: on)
    }
}

// MARK: - Quick Look


@MainActor
final class QuickPeek: NSObject, QLPreviewPanelDataSource {
    static let shared = QuickPeek()
    private var url: URL?

    static func show(_ url: URL) {
        shared.url = url
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = shared
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { 1 }
    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated { (url ?? URL(fileURLWithPath: "/")) as NSURL }
    }
}

struct LibraryOverlay: View {
    @ObservedObject var browser: Browser
    @ObservedObject private var state = LibraryState.shared

    var body: some View {
        if state.isOpen(browser) {
            // The rest of the window dimmed while the Library is out, as
            // Arc's: a click on it puts the Library away.
            Color.black.opacity(0.28)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { state.close() }
                .transition(.opacity)
            if state.sharing {
                ShareCard { withAnimation(Motion.settle) { state.sharing = false } }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.scale(scale: 0.94).combined(with: .opacity))
                    .zIndex(2)
            }
            // Where the column is, as Arc's Library takes the sidebar's
            // place: at the window's edge, a card on the same gap and corner
            // as the page's, never out in the middle of the page.
            let right = browser.prefs.sidePosition == .right
            HStack(spacing: 0) {
                if right { Spacer(minLength: 0) }
                LibraryView(browser: browser, loot: browser.loot, archive: browser.archive)
                    .frame(width: LibraryView.width)
                    .frame(maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
                    .shadow(color: .black.opacity(0.22), radius: 14, x: right ? -4 : 4)
                    .onHover { state.hover($0) }
                    .padding(Metrics.cardGap)
                if !right { Spacer(minLength: 0) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.move(edge: right ? .trailing : .leading).combined(with: .opacity))
        }
    }
}

// MARK: - Share Search with a friend

/// Arc's gift card: a dark card, a big title, the link on a ticket with
/// torn edges and Copy Link under it.
struct ShareCard: View {
    static let link = "https://searchbrowser.app"
    static let note = "Here’s a link to download Search, the browser I was telling you about!"
    let close: () -> Void
    @State private var copied = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white.opacity(0.8)).frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }
            Image(systemName: "gift.fill")
                .font(.system(size: 40, weight: .regular))
                .foregroundStyle(Color(hex: "#5B5BF0"))
                .padding(.top, 54)
            Text("Share Search\nwith a friend")
                .font(.system(size: 42, weight: .heavy, design: .rounded))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
                .lineSpacing(-4)
                .padding(.top, 16)
            Text("Thanks for sharing Search!")
                .font(.system(size: 15))
                .foregroundStyle(.white.opacity(0.9))
                .padding(.top, 18)
            ticket.padding(.top, 26)
            Spacer(minLength: 40)
        }
        .padding(18)
        .frame(width: 450, height: 600)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(hex: "#151B2E")))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 30, y: 12)
    }

    private var ticket: some View {
        let green = Color(hex: "#34D399")
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                Text(Self.note).font(.system(size: 13.5, weight: .medium))
                Text(Self.link).font(.system(size: 13.5, weight: .medium)).textSelection(.enabled)
            }
            .foregroundStyle(.white)
            .padding(10)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle().fill(green).frame(height: 1).mask(
                HStack(spacing: 3) { ForEach(0..<70, id: \.self) { _ in Rectangle().frame(width: 3) } })
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("\(Self.note)\n\n\(Self.link)", forType: .string)
                withAnimation(Motion.quick) { copied = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { withAnimation(Motion.quick) { copied = false } }
            } label: {
                Text(copied ? "COPIED" : "COPY LINK")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(hex: "#22C08A")))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(8)
            .background(green.opacity(0.85))
        }
        .background(Color(hex: "#1D2A33"))
        .overlay(Rectangle().strokeBorder(green, lineWidth: 1.5))
        .mask(TornEdges())
        .frame(width: 282)
    }
}

/// A ticket's zig-zag top and bottom.
private struct TornEdges: Shape {
    func path(in rect: CGRect) -> Path {
        let tooth: CGFloat = 8, depth: CGFloat = 3
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY + depth))
        var x = rect.minX
        while x < rect.maxX {
            p.addLine(to: CGPoint(x: min(rect.maxX, x + tooth / 2), y: rect.minY))
            p.addLine(to: CGPoint(x: min(rect.maxX, x + tooth), y: rect.minY + depth))
            x += tooth
        }
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - depth))
        x = rect.maxX
        while x > rect.minX {
            p.addLine(to: CGPoint(x: max(rect.minX, x - tooth / 2), y: rect.maxY))
            p.addLine(to: CGPoint(x: max(rect.minX, x - tooth), y: rect.maxY - depth))
            x -= tooth
        }
        p.closeSubpath()
        return p
    }
}
