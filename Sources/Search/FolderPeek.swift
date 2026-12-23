import AppKit
import SwiftUI

// A look into a folded pin folder or tab group (#1585): rest the pointer on its heading
// and a small list beside the column shows the folder's own pages, the one
// looked at last first (PinTree.peek). A click on one goes to it as its row
// would, and the folder stays folded, the page under its heading as the
// page in front always is. Its own small window, as the tab's offers are
// (TabOffers.swift): it never takes the keys from the page. It goes once
// the pointer has been off the heading and the list a moment, at a key or
// a click elsewhere, as the folder opens or changes, as the column folds
// away and as Search goes to the back. Settings › Spaces & Pins › Peek
// into folded folders and groups; off unless turned on.

@MainActor
enum FolderPeek {
    /// How long the pointer rests on a heading before the list comes.
    static let delay: TimeInterval = 0.5
    /// How long the pointer may be off both, crossing from one to the other.
    static let grace: TimeInterval = 0.3

    private static var panel: Panel?
    private static weak var browser: Browser?
    private static var folder: UUID?
    private static var pages: [Tab.ID] = []
    /// The heading on screen, as the list opened.
    private static var heading: NSRect = .zero
    private static var awaySince: TimeInterval?
    private static var waiting: DispatchWorkItem?
    /// The heading `waiting` is for. Only its own leaving calls it off: from
    /// one folder to the next, the last one's leaving, and its list going,
    /// come while the next one's is waiting.
    private static var waitingFor: UUID?
    private static var watching: DispatchWorkItem?
    private static var monitor: Any?
    private static var resign: Any?

    static var isShown: Bool { panel != nil }
    /// The folder or group whose list is up.
    static var shown: UUID? { panel == nil ? nil : folder }

    /// A test's window is on no screen and never in front, and the pointer is
    /// wherever it was left: a test says both.
    static var testInFront = false
    static var testPointer: NSPoint?

    /// The pointer onto a folder's heading (`on`) or off it. `view` stands
    /// behind the heading, measured only when the list opens.
    static func hover(_ on: Bool, folder id: UUID, view: NSView?, in browser: Browser) {
        if on || waitingFor == id { callOff() }
        // Back on the heading from its list: the list stays as it is.
        if folder == id, self.browser === browser, panel != nil { return }
        guard on, refusal(id, in: browser) == nil else { return }
        let work = DispatchWorkItem { [weak browser, weak view] in
            MainActor.assumeIsolated {
                guard let browser, let view else { return }
                show(id, view: view, in: browser)
            }
        }
        waiting = work
        waitingFor = id
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// The heading gone from the column: its list with it.
    static func gone(_ id: UUID, from browser: Browser) {
        if waitingFor == id { callOff() }
        if folder == id, self.browser === browser { putAway() }
    }

    /// Why the list for `id` would not be shown now, nil when it would.
    /// `opening`: a button held down is a drag or a click on its way, but
    /// once the list is up, it is the click on one of its rows.
    static func refusal(_ id: UUID, in browser: Browser, opening: Bool = true) -> String? {
        if !browser.prefs.pinFolderPeek { return "off" }
        let foldedFolder = browser.pinFolders.first { $0.id == id }.map { $0.collapsed && !$0.isLive } ?? false
        let foldedGroup = browser.tabGroups.first { $0.id == id }?.collapsed ?? false
        guard foldedFolder || foldedGroup else { return "not a folded folder" }
        if browser.editingPinFolder == id || browser.editingGroupID == id { return "being renamed" }
        if listed(id, in: browser).isEmpty { return "no pages" }
        if browser.folded && !browser.peeking { return "column away" }
        if opening, NSEvent.pressedMouseButtons != 0 { return "a button is down" }
        guard let window = browser.window, window.isVisible,
              testInFront || (window.isKeyWindow && NSApp.isActive) else {
            return "window not in front"
        }
        return nil
    }

    /// A pin folder's pages, or else a tab group's.
    static func listed(_ id: UUID, in browser: Browser) -> [Tab] {
        browser.pinFolders.contains { $0.id == id } ? browser.folderPeek(id) : browser.groupPeek(id)
    }

    private static func show(_ id: UUID, view: NSView, in browser: Browser) {
        guard refusal(id, in: browser) == nil, let window = view.window, window === browser.window else { return }
        hide()
        let tabs = listed(id, in: browser)
        let name = browser.pinFolders.first { $0.id == id }?.name ?? browser.tabGroups.first { $0.id == id }?.name ?? ""
        let host = Host(rootView: AnyView(FolderPeekList(browser: browser, name: name, pages: tabs)))
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        let panel = Panel(contentRect: host.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = true
        panel.appearance = window.appearance

        // Beside the heading, on the page's side of it, its top in line with
        // the heading's, and close enough that the pointer crossing to it
        // never leaves the column: folded away, the column stays out over a
        // window of Search's own (Fold.follow). Kept on the screen.
        let rect = window.convertToScreen(view.convert(view.bounds, to: nil))
        let onRight = browser.prefs.sidePosition == .right
        var origin = NSPoint(x: onRight ? rect.minX - 6 - size.width : rect.maxX + 6, y: rect.maxY - size.height + 6)
        // Tabs along the top have no column: the list hangs below the heading.
        if !browser.prefs.sidebar { origin = NSPoint(x: rect.minX, y: rect.minY - 6 - size.height) }
        if let visible = window.screen?.visibleFrame {
            origin.y = max(visible.minY + 4, min(origin.y, visible.maxY - size.height - 4))
            origin.x = max(visible.minX + 4, min(origin.x, visible.maxX - size.width - 4))
        }
        panel.setFrameOrigin(origin)
        window.addChildWindow(panel, ordered: .above)
        self.panel = panel
        self.browser = browser
        folder = id
        pages = tabs.map(\.id)
        heading = rect
        awaySince = nil

        // Away at a click or a key anywhere but the list, and as Search goes
        // to the back.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel]) { event in
            MainActor.assumeIsolated { if event.window !== self.panel { hide() } }
            return event
        }
        resign = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil,
                                                        queue: .main) { _ in MainActor.assumeIsolated { hide() } }
        watch()
    }

    /// Looked at again ten times a second while it is up: the pointer, the
    /// folder and its pages, the column. Nothing is watched while it isn't.
    private static func watch() {
        let work = DispatchWorkItem {
            MainActor.assumeIsolated {
                guard let panel, let browser, let folder else { return putAway() }
                guard refusal(folder, in: browser, opening: false) == nil, listed(folder, in: browser).map(\.id) == pages
                else { return putAway() }
                let pointer = testPointer ?? NSEvent.mouseLocation
                let now = ProcessInfo.processInfo.systemUptime
                if heading.insetBy(dx: -4, dy: -2).contains(pointer) || panel.frame.insetBy(dx: -4, dy: -4).contains(pointer) {
                    awaySince = nil
                } else if let since = awaySince {
                    if now - since > grace { return putAway() }
                } else {
                    awaySince = now
                }
                watch()
            }
        }
        watching = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: work)
    }

    /// A row clicked: its page, as a click on the pin's own row goes to it.
    static func open(_ tab: Tab, in browser: Browser) {
        hide()
        guard browser.tabs.contains(where: { $0 === tab }) else { return }
        browser.clearTabSelection()
        browser.select(tab, taking: true)
    }

    /// The list away, and none on its way either.
    static func hide() {
        callOff()
        putAway()
    }

    private static func callOff() {
        waiting?.cancel()
        waiting = nil
        waitingFor = nil
    }

    /// The list away, one waiting for another heading left to come.
    private static func putAway() {
        if let panel { PinPreview.hide(ifIn: panel) }
        watching?.cancel()
        watching = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let resign { NotificationCenter.default.removeObserver(resign) }
        resign = nil
        folder = nil
        pages = []
        guard let panel else { return }
        self.panel = nil
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    /// Where a heading is: an AppKit view behind it, read only as its list
    /// opens, rather than its frame sent up on every frame of a scroll.
    final class Spot { weak var view: NSView? }

    struct Holder: NSViewRepresentable {
        let spot: Spot
        func makeNSView(context: Context) -> NSView {
            let view = Bare()
            spot.view = view
            return view
        }
        func updateNSView(_ view: NSView, context: Context) { spot.view = view }
    }

    /// Only there to be measured: clicks go to the heading in front.
    private final class Bare: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    /// Takes the first click though its window never becomes key.
    private final class Host: NSHostingView<AnyView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

/// The list: the folder's name, then a row for each page, its icon and title.
private struct FolderPeekList: View {
    let browser: Browser
    let name: String
    let pages: [Tab]

    static let width: CGFloat = 240
    static let row: CGFloat = 26
    /// Rows shown before the list scrolls.
    static let most = 12

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.bottom, 2)
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    ForEach(pages) { tab in FolderPeekRow(browser: browser, tab: tab) }
                }
            }
            .scrollIndicators(pages.count > Self.most ? .automatic : .never)
            .frame(height: Self.row * CGFloat(min(pages.count, Self.most)))
        }
        .padding(6)
        .frame(width: Self.width, alignment: .leading)
        .background(Palette.ground)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .padding(1)
    }
}

private struct FolderPeekRow: View {
    let browser: Browser
    @ObservedObject var tab: Tab
    @State private var hovering = false
    @State private var spot = FolderPeek.Spot()

    var body: some View {
        HStack(spacing: 8) {
            Mark(icon: tab.icon, letter: tab.monogram, size: 15, dim: tab.asleep)
            Text(tab.label)
                .font(.system(size: 12))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 8)
        .frame(height: FolderPeekList.row)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hovering ? Palette.hover : .clear))
        .contentShape(Rectangle())
        .background(FolderPeek.Holder(spot: spot))
        .onHover { hovering = $0; PinPreview.hover($0, tab: tab, in: browser, anchor: spot.view) }
        .onTapGesture { FolderPeek.open(tab, in: browser) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tab.label)
        .accessibilityAddTraits(.isButton)
    }
}

extension Browser {
    /// A folded tab group's pages as its peek lists them, the one looked at
    /// last first, as folderPeek does. None while the peek is off, or for a
    /// group that is open or gone. With the tabs on top it lists too: the
    /// list hangs below the heading.
    func groupPeek(_ id: UUID) -> [Tab] {
        guard prefs.pinFolderPeek, tabGroups.first(where: { $0.id == id })?.collapsed == true else { return [] }
        let members = tabs.filter { $0.groupID == id }
        let visible = visibleTabIDs
        let now = Date()
        let order = PinTree.lookedFirst(members.map { tab in
            (tab.id, visible.contains(tab.id) ? now : (tab.looked ? tab.touched : nil))
        })
        let byID = Dictionary(members.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return order.compactMap { byID[$0] }
    }
}
