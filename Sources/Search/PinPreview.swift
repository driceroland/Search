import AppKit
import SwiftUI

// A glance at a tab (idea 1205): rest the pointer on any tab in the column,
// a pinned square or a row (#1834), and, after a moment, a small card beside
// it shows a picture of its page, its title and, for a mailbox, how many are
// unread — the way Chrome's tab hover cards and Arc's previews do, without
// going to it. Moving along the tabs while one is up shows the next at once.
//
// Only what is already there is shown: a page that is loaded is pictured as
// it is, one asleep by the picture kept for its waking, and one never opened
// since launch by its name alone. Nothing is loaded or woken to be shown.
//
// The card is drawn only: clicks go through it, and it goes as the pointer
// leaves the tab, at a click, or as Search goes to the back. Settings ›
// Spaces › Pins › Preview pins on hover, on unless turned off; every tab
// with Preview every tab on hover, off unless turned on (#2057).

/// What a page's title says is waiting, beyond the "(3) …" at its front
/// that Unread reads: a mailbox's own way of saying it, "Inbox (3) – … –
/// Gmail".
enum Glance {
    /// Webmail that says its unread count inside its title.
    static let mailHosts: Set<String> = [
        "mail.google.com",
        "outlook.live.com",
        "outlook.office.com",
        "outlook.office365.com",
        "mail.proton.me",
        "app.fastmail.com",
        "mail.yahoo.com",
        "mail.zoho.com",
        "app.hey.com",
    ]

    /// The unread count, as the pin's badge shows one: "3", "99+"; nil for none.
    static func unread(title: String, host: String?) -> String? {
        if let front = Unread.count(in: title) {
            return front
        }
        guard let host = host?.lowercased(), mailHosts.contains(host) else {
            return nil
        }
        // The mailbox's own part, before the account and the site's name.
        let first = title.components(separatedBy: " - ").first ?? title
        let part = first.components(separatedBy: " – ").first ?? first
        guard let open = part.firstIndex(of: "("), let close = part[open...].firstIndex(of: ")") else {
            return nil
        }
        let inside = part[part.index(after: open)..<close].replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: ".", with: "").replacingOccurrences(of: "\u{202F}", with: "")
            .replacingOccurrences(of: " ", with: "")
        return Unread.count(in: "(\(inside))")
    }
}

@MainActor
enum PinPreview {
    /// How long the pointer rests before the first card; the next pin's
    /// while one is up.
    static let firstDelay: TimeInterval = 0.6
    static let nextDelay: TimeInterval = 0.08

    private static var panel: NSPanel?
    private weak static var shownTab: Tab?
    /// The windows the shown card, and the one waiting to be, hang from:
    /// nil for the column's own window (anchor-less) or none at all.
    private weak static var shownFrom: NSWindow?
    private weak static var pendingFrom: NSWindow?
    private static var waiting: DispatchWorkItem?
    private static var leaving: DispatchWorkItem?
    private static var monitor: Any?
    private static var resign: Any?
    /// For the bench: the last card asked for, shown or not, and why not.
    private(set) static var last: [String: Any] = [:]

    static var isShown: Bool {
        panel != nil
    }

    /// The pointer onto a tab's square or row (`on`) or off it. `anchor` is
    /// the view the card hangs from when the tab is not in the column, as in
    /// a peek list.
    static func hover(_ on: Bool, tab: Tab, in browser: Browser, anchor: NSView? = nil) {
        waiting?.cancel()
        waiting = nil
        pendingFrom = nil
        guard on else {
            // A moment's grace, for the pointer going from one tab to the
            // next: the card is taken by the next one, not put away first.
            let away = DispatchWorkItem { MainActor.assumeIsolated { hide() } }
            leaving = away
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: away)
            return
        }
        guard browser.prefs.pinPreviews else {
            return
        }
        leaving?.cancel()
        leaving = nil
        let delay = panel == nil ? firstDelay : nextDelay
        let work = DispatchWorkItem { [weak tab, weak browser, weak anchor] in
            MainActor.assumeIsolated {
                guard let tab, let browser else {
                    return
                }
                show(tab, in: browser, anchor: anchor)
            }
        }
        waiting = work
        pendingFrom = anchor?.window
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Why a card for `tab` would not be shown now, nil when it would.
    /// `anchor`, when given, is the place the card hangs from, in place of
    /// the tab's own square or row.
    static func refusal(_ tab: Tab, in browser: Browser, anchor: NSView? = nil) -> String? {
        if !browser.prefs.pinPreviews {
            return "off"
        }
        // Any tab, not only a pin, with Preview every tab on hover (#2057).
        if tab.pin == nil, !browser.prefs.tabPreviews {
            return "not a pin"
        }
        if browser.active === tab {
            return "the tab in front"
        }
        if browser.visibleTabIDs.contains(tab.id) {
            return "the tab in front"
        }
        if browser.editingPin == tab.id {
            return "being renamed"
        }
        if NSEvent.pressedMouseButtons != 0 {
            return "a button is down"
        }
        guard let window = browser.window, window.isVisible, window.isKeyWindow, NSApp.isActive else {
            return "window not in front"
        }
        if anchor == nil, SiteCardPanel.pin(for: tab.id, in: window) == nil {
            return "no place"
        }
        return nil
    }

    private static func show(_ tab: Tab, in browser: Browser, anchor: NSView?) {
        let why = refusal(tab, in: browser, anchor: anchor)
        last = [
            "tab": tab.id.uuidString,
            "shown": why == nil,
            "why": why ?? "",
            "unread": glance(tab) ?? "",
            "picture": !tab.asleep || tab.hasKeptPicture,
        ]
        guard why == nil else {
            return
        }
        if shownTab === tab, panel != nil {
            return
        }
        // The picture first, so the card comes in at its size: the one
        // kept for a sleeping page, or the page as it is. A private tab's
        // page is never pictured outside it.
        asked = tab.id
        guard !tab.shy else {
            return present(tab, picture: nil, in: browser, anchor: anchor)
        }
        tab.preview(width: PinPreviewCard.width) { [weak tab, weak browser, weak anchor] image in
            MainActor.assumeIsolated {
                guard let tab, let browser, asked == tab.id else {
                    return
                }
                present(tab, picture: image, in: browser, anchor: anchor)
            }
        }
    }

    /// The pin a picture is on its way for.
    private static var asked: UUID?

    private static func present(_ tab: Tab, picture: NSImage?, in browser: Browser, anchor: NSView?) {
        // Still on it, and still nothing in the way. A weak anchor that has
        // gone (its list closed) is a refusal too.
        guard refusal(tab, in: browser, anchor: anchor) == nil,
              let window = browser.window,
              let square = anchor ?? SiteCardPanel.pin(for: tab.id, in: window) else {
            return
        }
        hide()
        shownTab = tab
        shownFrom = square.window
        last["pictured"] = picture != nil

        let card = PinPreviewCard(tab: tab, unread: glance(tab), picture: picture)
        let host = NSHostingView(rootView: card)
        host.sizingOptions = [.intrinsicContentSize]
        let size = host.fittingSize
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = true
        panel.appearance = window.appearance

        // Beside the square, on the page's side of it, its top in line with
        // the square's; kept on the screen.
        // The anchor may sit in another window (the peek list's own panel),
        // so it is converted through its own.
        let onScreen = square.window.map { $0.convertToScreen(square.convert(square.bounds, to: nil)) } ?? .zero
        let pageOnRight = onScreen.midX < window.frame.midX
        var origin = NSPoint(
            x: pageOnRight ? onScreen.maxX + 10 : onScreen.minX - 10 - size.width,
            y: onScreen.maxY - size.height + 4
        )
        if let visible = window.screen?.visibleFrame {
            origin.y = max(visible.minY + 4, min(origin.y, visible.maxY - size.height - 4))
            origin.x = max(visible.minX + 4, min(origin.x, visible.maxX - size.width - 4))
        }
        panel.setFrameOrigin(origin)
        panel.alphaValue = 0
        window.addChildWindow(panel, ordered: .above)
        if Motion.reduced {
            panel.alphaValue = 1
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                panel.animator().alphaValue = 1
            }
        }
        self.panel = panel

        // Away at any click or key, and as Search goes to the back — save a
        // press on a corner speaker, which is the tab's own button: the card
        // is a glance the pointer hasn't left, not a menu the press dismisses.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [
            .leftMouseDown,
            .rightMouseDown,
            .otherMouseDown,
            .keyDown,
            .scrollWheel,
        ]) { event in
            MainActor.assumeIsolated {
                if dismisses(event) {
                    hide()
                }
            }
            return event
        }
        resign = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { _ in MainActor.assumeIsolated { hide() } }
    }

    /// Whether a local event takes a shown card away. The monitor hands it
    /// only the press, key and scroll kinds; a left press on a corner
    /// speaker is the tab's own button, and the pointer is still on the tab,
    /// so it leaves the glance up.
    static func dismisses(_ event: NSEvent) -> Bool {
        event.type != .leftMouseDown || CornerSpeaker.hovered.isEmpty
    }

    /// Whether a card hanging from `from` is the one that goes with `window`.
    static func hangs(from: NSWindow?, in window: NSWindow) -> Bool {
        from === window
    }

    /// Away only the card that hangs from `window` (a peek list closing),
    /// shown or waiting; a column row's card is left alone.
    static func hide(ifIn window: NSWindow) {
        if hangs(from: pendingFrom, in: window) {
            waiting?.cancel()
            waiting = nil
            asked = nil
        }
        if hangs(from: shownFrom, in: window) {
            close()
        }
    }

    static func hide() {
        waiting?.cancel()
        waiting = nil
        asked = nil
        close()
    }

    private static func close() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
        if let resign {
            NotificationCenter.default.removeObserver(resign)
        }
        resign = nil
        shownTab = nil
        shownFrom = nil
        guard let panel else {
            return
        }
        self.panel = nil
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    /// What the pin's page says is waiting, awake: asleep, the title it last
    /// had may be long out of date (as Tab.unread).
    static func glance(_ tab: Tab) -> String? {
        tab.asleep ? nil : Glance.unread(title: tab.title, host: tab.pageAddress?.host())
    }
}

/// The card: the page's picture when there is one, then its title, and
/// what is waiting.
struct PinPreviewCard: View {
    let tab: Tab
    let unread: String?
    let picture: NSImage?

    static let width: CGFloat = 260

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let picture {
                Image(nsImage: picture)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: Self.width, height: Self.width * 0.62, alignment: .top)
                    .clipped()
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(tab.title.isEmpty ? tab.label : tab.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    if let host = tab.pageAddress.map(SiteCard.site) {
                        Text(host).lineLimit(1)
                    }
                    if let unread {
                        Text("·")
                        Text("\(unread) unread").foregroundStyle(Palette.ink)
                    } else if tab.asleep {
                        Text("·")
                        Text("Asleep")
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(Palette.muted)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .frame(width: Self.width, alignment: .leading)
        }
        .background(Palette.ground)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .padding(1)
    }
}
