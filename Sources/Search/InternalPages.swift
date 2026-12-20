import AppKit
import SwiftUI

// Search's own pages — Settings, History, Downloads, Bookmarks, Passwords,
// Bring Things Over and the release notes — each in a tab of its own, as
// chrome://settings is in Chrome, rather than a card over the page. A tab
// is something you can leave open beside your work, come back to with ⌃Tab,
// put beside a page in Split View, and close with ⌘W like any other.
//
// One tab of each kind per window: asking again goes to the one already
// open. Each has an address of its own, search://settings/privacy, which
// the field shows, the session keeps, and code can open directly. Nothing
// about them reaches WebKit: the tab holds no web view while it shows one.

/// Which of Search's own pages, and where inside it.
struct InternalPage: Equatable {
    enum Kind: String, CaseIterable {
        case settings, history, downloads, bookmarks, passwords, archive
        case importing = "import"
        case notes = "release-notes"
    }

    var kind: Kind
    /// Settings' section, or the browser Bring Things Over starts at.
    var detail: String?

    init(_ kind: Kind, _ detail: String? = nil) {
        self.kind = kind
        self.detail = detail?.isEmpty == true ? nil : detail
    }

    static let scheme = "search"

    /// search://settings, search://settings/privacy, search://import/Arc.
    init?(url: URL) {
        guard url.scheme?.lowercased() == InternalPage.scheme,
              let host = url.host()?.lowercased(),
              let kind = Kind(rawValue: host)
        else {
            return nil
        }
        let rest = url.path(percentEncoded: false).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        self.init(kind, rest)
    }

    var url: URL {
        var text = "\(InternalPage.scheme)://\(kind.rawValue)"
        if let detail, let path = detail.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) {
            text += "/" + path
        }
        return URL(string: text) ?? URL(string: "\(InternalPage.scheme)://\(kind.rawValue)")!
    }

    var title: String {
        switch kind {
        case .settings:
            return "Settings"
        case .history:
            return "History"
        case .downloads:
            return "Downloads"
        case .bookmarks:
            return "Bookmarks"
        case .passwords:
            return "Passwords"
        case .archive:
            return "Archived Tabs"
        case .importing:
            return "Bring Things Over"
        case .notes:
            return "What's New"
        }
    }

    var symbol: String {
        switch kind {
        case .settings:
            return "gearshape"
        case .history:
            return "clock"
        case .downloads:
            return "arrow.down.circle"
        case .bookmarks:
            return "book"
        case .passwords:
            return "key"
        case .archive:
            return "archivebox"
        case .importing:
            return "square.and.arrow.down"
        case .notes:
            return "sparkles"
        }
    }

    /// The tab's icon: the symbol, drawn as a template so it takes the
    /// colour of the row it sits in (see Mark).
    var glyph: NSImage? {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        image?.isTemplate = true
        return image
    }
}

private struct AsTabKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True when a panel is drawn as a page in a tab of its own rather than
    /// as a card over the page: the plate gives up its card, its shadow and
    /// its cross, and its lists take the height the window gives them.
    var asTab: Bool {
        get { self[AsTabKey.self] }
        set { self[AsTabKey.self] = newValue }
    }
}

/// A list's height: capped on a card, as tall as the window in a tab.
private struct ListHeight: ViewModifier {
    @Environment(\.asTab) private var asTab
    let cap: CGFloat

    func body(content: Content) -> some View {
        if asTab {
            content.frame(maxHeight: .infinity, alignment: .top)
        } else {
            content.frame(maxHeight: cap)
        }
    }
}

extension View {
    func listHeight(_ cap: CGFloat) -> some View {
        modifier(ListHeight(cap: cap))
    }
}

struct OwnPageScale: ViewModifier {
    let zoom: CGFloat

    func body(content: Content) -> some View {
        GeometryReader { geometry in
            content
                .scaleEffect(zoom, anchor: .topLeading)
                .frame(
                    width: geometry.size.width / zoom,
                    height: geometry.size.height / zoom,
                    alignment: .topLeading
                )
        }
    }
}

extension View {
    func ownPageScale(_ zoom: CGFloat) -> some View {
        modifier(OwnPageScale(zoom: zoom))
    }
}

/// One of Search's own pages, where a web page would be: on the stage, on
/// its card when pages are cards, in either pane of a pair.
struct InternalPageView: View {
    @ObservedObject var browser: Browser
    @ObservedObject var tab: Tab
    let page: InternalPage
    var corner: CGFloat = 0
    var squareTop = false

    var body: some View {
        content
            .ownPageScale(tab.zoom)
            .environment(\.asTab, true)
            // In English, as the words are: symbols the Mac draws per
            // language (textformat.size) came out as 大小 for someone whose
            // Mac is in Chinese (#1049). The region stays theirs.
            .environment(\.locale, Locale(languageCode: .english, languageRegion: Locale.current.region))
            // Its own state for each kind: History's search box doesn't
            // follow you into Downloads.
            .id(page.kind)
            // As large as the room it is given and never larger: Settings
            // can't be narrower than about 540 points, and in a narrower
            // pane of a pair its frame grew to that and was drawn centred
            // on the pane, past both of its edges — over the page beside it
            // and over the tabs column, seen through with Glass on (idea
            // 833). Held to the pane, from its leading edge, and cut there.
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.ground)
            .clipShape(Metrics.cardOutline(corner, squareTop: squareTop))
            // In a pair, a click on this page makes it the one with the keys,
            // as a click on a web page does (see PageView.onKeys).
            .simultaneousGesture(TapGesture().onEnded {
                if browser.activeID != tab.id, browser.split(for: tab) != nil {
                    browser.focusPane(tab)
                }
            })
            .onAppear { OwnPageWheel.began() }
            .onDisappear { OwnPageWheel.ended() }
            .transition(.opacity)
    }

    @ViewBuilder
    private var content: some View {
        switch page.kind {
        case .settings:
            SettingsPanel(browser: browser, prefs: browser.prefs, asked: page.detail, tabID: tab.id)
        case .history:
            HistoryPanel(browser: browser)
        case .downloads:
            DownloadsPanel(browser: browser, loot: browser.loot)
        case .bookmarks:
            BookmarksPanel(browser: browser, bookmarks: browser.bookmarks)
        case .passwords:
            // The list is read each time the page is drawn, whichever way it
            // came: brought back from the last session, Settings › Passwords ›
            // Open… turning the Settings tab into it, Back or Forward. Here,
            // under `.id(page.kind)`, and not on the view around it, which a
            // tab going from one of these pages to another keeps: there it
            // ran once, and the page reached from Settings said "Nothing kept
            // yet" while the sign-in box offered the accounts.
            PasswordsPanel(browser: browser)
                .onAppear { browser.relist() }
        case .archive:
            ArchivePanel(browser: browser, archive: browser.archive)
        case .importing:
            ImportPanel(browser: browser)
        case .notes:
            ReleaseNotesPanel { browser.putAway(.notes) }
        }
    }
}

@MainActor
enum OwnPageWheel {
    private static var depth = 0
    private static var monitor: Any?

    static func began() {
        depth += 1
        guard depth == 1, monitor == nil else {
            return
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify]) { event in
            guard let browser = Browsers.all.first(where: { $0.window === event.window }),
                  browser.handlesOwnPageZoom
            else {
                return event
            }
            if event.type == .magnify {
                browser.zoom(by: 1 + event.magnification)
                return nil
            }
            guard let factor = WheelZoom.factor(event.wheel, on: Shared.prefs.wheelZoom) else {
                return event
            }
            browser.zoom(by: factor)
            return nil
        }
    }

    static func ended() {
        depth = max(0, depth - 1)
        guard depth == 0, let monitor else {
            return
        }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
    }
}
