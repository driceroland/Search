import SwiftUI
import AppKit

/// The address bar's panel (oasis): what you do with the page in front, in
/// one glass card under the address. A row of quick actions, the extensions
/// as a grid of tiles, the site's switches as rows that say what they are
/// set to, and at the foot the connection and everything else the site card
/// has, one press away.
struct SiteHub: View {
    let browser: Browser
    @ObservedObject var tab: Tab
    @ObservedObject private var store = SpoofStore.shared
    @ObservedObject private var shield = Shield.shared
    /// The full site card in place of the hub (… and the connection pill).
    @State private var card: Card?
    let close: () -> Void

    enum Card { case all, connection }

    static let width: CGFloat = 252
    private static let gap: CGFloat = 8

    var body: some View {
        Group {
            if let card {
                SiteCard(browser: browser, tab: tab, deeper: card == .connection, close: close)
            } else {
                hub
            }
        }
        .animation(Motion.quick, value: card)
    }

    private var hub: some View {
        VStack(alignment: .leading, spacing: 14) {
            actions
            extensionsGrid
            settings
            foot
        }
        .padding(12)
        .frame(width: Self.width)
    }

    // MARK: - the quick actions

    private var bookmarked: Bool {
        tab.address.map { browser.bookmarks.bookmark(for: $0) != nil } ?? false
    }

    private var actions: some View {
        HStack(spacing: Self.gap) {
            Tile(symbol: bookmarked ? "bookmark.fill" : "bookmark", on: bookmarked,
                 help: bookmarked ? "Bookmarked" : "Bookmark This Page") {
                close()
                browser.bookmark(tab)
            }
            Tile(symbol: store.applies(to: tab.pageAddress) ? "theatermasks.fill" : "theatermasks",
                 on: store.applies(to: tab.pageAddress),
                 help: "Spoof Mode for This Site") {
                browser.toggleSpoof()
            }
            .disabled(!browser.canSpoof)
            Tile(symbol: "camera", help: "Capture…") {
                close()
                browser.toggleSnap()
            }
            Tile(symbol: "square.and.arrow.up", help: "Share…") {
                close()
                browser.share()
            }
        }
    }

    // MARK: - extensions

    @ViewBuilder private var extensionsGrid: some View {
        if #available(macOS 15.4, *) {
            HubExtensions(browser: browser, extensions: .shared, close: close)
        }
    }

    // MARK: - the site's switches

    @ViewBuilder private var settings: some View {
        VStack(alignment: .leading, spacing: 6) {
            Heading("Settings")
            VStack(spacing: 2) {
                if let host = SiteCard.blockerHost(tab, browser) {
                    let on = !shield.isPaused(on: host)
                    SettingLine(symbol: on ? "shield.lefthalf.filled" : "shield.slash", title: "Tracking Protection",
                                state: on ? "Enabled" : "Disabled", on: on) {
                        if on { shield.pause(host, true) } else { shield.resumeBlocking(on: host) }
                        tab.reload()
                    }
                }
                if browser.canSpoof {
                    let on = store.applies(to: tab.pageAddress)
                    SettingLine(symbol: on ? "theatermasks.fill" : "theatermasks", title: "Spoof Mode",
                                state: on ? "Enabled" : "Disabled", on: on) {
                        browser.toggleSpoof()
                    }
                }
                if browser.canDusk(tab) {
                    SettingLine(symbol: tab.dusked ? "moon.fill" : "moon", title: "Darken This Site",
                                state: tab.dusked ? "Enabled" : "Disabled", on: tab.dusked) {
                        browser.dusk(!tab.dusked, tab)
                    }
                }
            }
        }
    }

    // MARK: - the foot

    private var secure: Bool {
        tab.pageAddress?.scheme?.lowercased() == "https" && tab.built?.hasOnlySecureContent != false
    }

    private var foot: some View {
        HStack(spacing: Self.gap) {
            if tab.isWeb {
                Button { card = .connection } label: {
                    HStack(spacing: 6) {
                        Image(systemName: secure ? "lock.fill" : "lock.open")
                            .font(.system(size: 11, weight: .semibold))
                        Text(secure ? "Secure" : "Not Secure")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(secure ? Palette.ink : Palette.unsafe)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(Capsule().fill(Palette.ink.opacity(0.08)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("The connection to this site")
            }
            Spacer(minLength: 0)
            Button { card = .all } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Palette.ink.opacity(0.08)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Everything for this site: zoom, permissions, sound…")
        }
    }

    // MARK: - parts

    struct Heading: View {
        let text: String
        init(_ text: String) { self.text = text }
        var body: some View {
            Text(text)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .padding(.leading, 2)
        }
    }

    /// A square tile: one of the quick actions, an extension, or +.
    struct Tile<Label: View>: View {
        var on = false
        var help = ""
        var height: CGFloat = 40
        let action: () -> Void
        @ViewBuilder let label: () -> Label
        @State private var hovering = false
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            Button(action: action) {
                label()
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Palette.ink.opacity(on ? 0.18 : hovering ? 0.13 : 0.08)))
                    .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .opacity(enabled ? 1 : 0.4)
            .onHover { hovering = $0 }
            .help(help)
            .animation(Motion.quick, value: hovering)
        }
    }

    /// A switch for the site, as a line: its mark in a circle, its name,
    /// and what it is set to now. Pressing it flips it.
    private struct SettingLine: View {
        let symbol: String
        let title: String
        let state: String
        let on: Bool
        let flip: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: flip) {
                HStack(spacing: 10) {
                    Image(systemName: symbol)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(on ? Palette.ground : Palette.ink)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(on ? Palette.ink.opacity(0.85) : Palette.ink.opacity(0.1)))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Palette.ink)
                        Text(state)
                            .font(.system(size: 11))
                            .foregroundStyle(Palette.muted)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(hovering ? Palette.ink.opacity(0.07) : .clear))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .accessibilityLabel(title)
            .accessibilityValue(state)
        }
    }
}

extension SiteHub.Tile where Label == AnyView {
    init(symbol: String, on: Bool = false, help: String, action: @escaping () -> Void) {
        self.init(on: on, help: help, action: action) {
            AnyView(Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Palette.ink))
        }
    }
}

/// The extensions, four to a row, with + to add one. Pressing one puts the
/// panel away and presses it as its own button does, its popup hanging from
/// the address bar's button.
@available(macOS 15.4, *)
private struct HubExtensions: View {
    let browser: Browser
    @ObservedObject var extensions: Extensions
    let close: () -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SiteHub.Heading("Extensions")
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(extensions.buttons) { button in
                    SiteHub.Tile(help: button.label, height: 40, action: { press(button.id) }) {
                        ExtensionTileIcon(button: button, size: 18)
                    }
                    .disabled(!button.enabled)
                    .contextMenu {
                        Button(button.pinned ? "Unpin from Address Bar" : "Pin to Address Bar") {
                            extensions.setPinned(button.id, !button.pinned)
                        }
                        Button("Manage Extensions…") { close(); extensions.openManager(in: browser) }
                    }
                }
                SiteHub.Tile(help: "Add an extension", height: 40, action: {
                    close()
                    extensions.openManager(in: browser)
                }) {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Palette.ink)
                }
            }
        }
    }

    private func press(_ id: String) {
        let anchor = SiteCardPanel.hubButton
        close()
        if let anchor, anchor.window != nil { extensions.registerAnchor(anchor, for: id, in: browser) }
        extensions.press(id, in: browser)
    }
}
