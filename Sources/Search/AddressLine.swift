import AppKit
import SwiftUI

// The address of the page in front, always in sight, for whoever wants it
// (Settings › Appearance › Window › Always show the address bar, #1227,
// #1240), with the site card's button at its end. Off unless asked for:
// Search shows the address when you go to change it, with ⌘L. On, it sits
// at the top of the column, as tall as a tab and in line with them, or
// before the tabs across the top, Small or Medium. With the tabs down a
// side it can go above the page instead, in a row of its own with back,
// forward and reload before it and the extensions after (Toolbar.swift).
//
// A click there is ⌘L's editing, in place: the same field, the address in
// it to type over, and the same suggestions hanging under the line rather
// than in the middle of the page (Browser.inlineEdit). ⌘L types here too
// while the line is on screen (idea 1435). A click anywhere else puts it away, as
// Escape does. Search's own pages show their own address, and a tab with
// nothing in it what to type.

enum AddressWidth: String, CaseIterable, Identifiable {
    case small, medium

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        }
    }

    var width: CGFloat {
        switch self {
        case .small: return 220
        case .medium: return 340
        }
    }
}

/// Where the address sits with the tabs down a side (Preferences.addressPlace).
enum AddressPlace: String, CaseIterable, Identifiable {
    case side, page

    var id: String { rawValue }

    var title: String {
        switch self {
        case .side: return "Sidebar"
        case .page: return "Above the page"
        }
    }
}

struct AddressLine: View {
    @ObservedObject var browser: Browser
    /// A tab's height in the column; the row's across the top.
    var height: CGFloat = 28
    var trailing: AnyView? = nil

    /// The room after it, before the tabs across the top.
    static let after: CGFloat = 8

    var body: some View {
        // The tab says when its address changes; the browser only which tab.
        if let tab = browser.active {
            Shown(browser: browser, tab: tab, height: height, trailing: trailing).id(tab.id)
        }
    }

    private struct Shown: View {
        @ObservedObject var browser: Browser
        @ObservedObject var tab: Tab
        let height: CGFloat
        let trailing: AnyView?
        @Environment(\.greys) private var greys
        @State private var frame: CGRect = .zero
        @State private var clicks: Any?
        /// The line and its site button, for the site card to hang under.
        @State private var line = ViewAnchor.Box()
        @State private var options = ViewAnchor.Box()

        private var address: String { tab.page?.url.absoluteString ?? tab.address?.absoluteString ?? "" }
        /// At rest, a web page reads as its site alone, as the address bar's
        /// panel is about the site (oasis): twitch.tv, not the whole address.
        private var site: String {
            guard tab.isWeb, let url = tab.page?.url ?? tab.address, let host = url.host(), !host.isEmpty else { return address }
            return Address.withoutWWW(host)
        }

        var body: some View {
            HStack(spacing: 6) {
                if browser.editingInline {
                    AddressField(browser: browser, size: 12)
                } else {
                    Text(site.isEmpty ? "Search or enter address" : site)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(site.isEmpty ? Palette.faint : Palette.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(address)
                    Spacer(minLength: 0)
                    if let trailing { trailing }
                    // Copy the page's address.
                    if tab.isWeb {
                        button("link", help: "Copy Address") { browser.copyAddress() }
                    }
                    // The site card (#1240), for a page on the web.
                    if tab.isWeb {
                        button("switch.2", help: "Site Settings, Extensions and More") {
                            guard let under = line.view, let from = options.view else { return }
                            SiteCardPanel.toggle(for: tab, in: browser, under: under, button: from)
                        }
                        .background(ViewAnchor(box: options))
                    }
                }
            }
            .font(.system(size: 12))
            .padding(.leading, 10)
            .padding(.trailing, browser.editingInline || !tab.isWeb ? 10 : 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: height)
            .background(greys.hover, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .background(ViewAnchor(box: line))
            .contentShape(Rectangle())
            .onTapGesture { if !browser.editing { browser.edit(); browser.inlineEdit = true } }
            .shortcutHelp("Type an address or a search", "file.openAddress")
            // ⌘L's suggestions, hanging under the line at its width.
            .overlay(alignment: .topLeading) {
                if browser.editingInline {
                    Omnibox(browser: browser, over: false, listOnly: frame.width)
                        .offset(y: height + 4)
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            .onChange(of: browser.editingInline, initial: true) { _, on in watch(on) }
            .onDisappear { watch(false) }
        }

        /// While it is being typed in, a click anywhere but the line and its
        /// suggestions puts it away, as Escape does; the click goes on to
        /// whatever it was for.
        private func watch(_ on: Bool) {
            if let clicks { NSEvent.removeMonitor(clicks) }
            clicks = nil
            guard on else { return }
            clicks = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
                MainActor.assumeIsolated {
                    guard browser.editingInline, let view = event.window?.contentView else { return }
                    let at = event.locationInWindow
                    let point = CGPoint(x: at.x, y: view.bounds.height - at.y)
                    // The line, and the room under it its suggestions take:
                    // a row is about 44 points, the list's edge 12 more.
                    let below = browser.offers.isEmpty ? 0 : CGFloat(browser.offers.count) * 44 + 16
                    let room = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height + below)
                    guard !room.contains(point) else { return }
                    browser.dismiss()
                }
                return event
            }
        }

        private func button(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
            Button(action: action) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.muted)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(help)
        }
    }
}

/// The theater masks beside the address: filled while Spoof Mode is on here.
struct SpoofButton: View {
    let browser: Browser
    @ObservedObject var tab: Tab
    @ObservedObject private var store = SpoofStore.shared

    var body: some View {
        let on = store.applies(to: tab.pageAddress)
        Button { browser.toggleSpoof() } label: {
            Image(systemName: on ? "theatermasks.fill" : "theatermasks")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(on ? Palette.ink : Palette.muted)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(on ? "Spoof Mode is on for this website. Click to turn it off; right-click for settings."
                 : "Turn on Spoof Mode for this website. Right-click for settings.")
        .accessibilityLabel("Spoof Mode")
        .accessibilityValue(on ? "On" : "Off")
        .contextMenu {
            Button(on ? "Turn Off Spoof Mode Here" : "Turn On Spoof Mode Here") { browser.toggleSpoof() }
            Button("Spoof Mode Settings…") { browser.showSpoofSettings() }
        }
    }
}

/// The AppKit view under a SwiftUI one, for a window to hang beside it.
private struct ViewAnchor: NSViewRepresentable {
    final class Box { weak var view: NSView? }
    let box: Box

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        box.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { box.view = view }
}
