import AppKit

// AppleScript, read-only, in Safari's words (#232): a window's `tabs` and
// its `current tab`, and each tab's `URL` and `name`; and the names of the
// window's `space` and `profile` (#836). A small window for a link
// (Little.swift) answers the same of its one page (#1977), and is never the
// window in front for `current profile`. Search.sdef says so, and build.sh
// puts it in the app. Nothing here runs anything in a page, or opens or
// closes a tab. The one thing a script can change is the profile in front
// (idea 465): `set current profile to profile "Work"` does what File ›
// Profile › Work does. There is no URL for it: a web page can open a URL.
// And, with Settings › Developer › Let scripts change a tab's address on, a
// tab's URL (#2668), for focus apps that send a site's tab elsewhere and
// back: an http or https address, or about:blank, in a tab of a browser
// window. Never a small window's page, never a private tab or window.
//
// Only an app allowed in System Settings › Privacy & Security › Automation
// gets this far. Private tabs are never shown to it: they are left out of
// the list, and a window whose tab in front is private has no current tab,
// space or profile (missing value).

/// A tab as a script sees it: where its page is and what it's called.
@MainActor
@objc(ScriptTab)
final class ScriptTab: NSObject {
    private let tab: Tab
    /// Its place among the tabs a script sees, private ones left out, which
    /// is what `tab N of window …` counts.
    private let index: Int
    private weak var window: NSWindow?

    init(_ tab: Tab, index: Int, in window: NSWindow) {
        self.tab = tab
        self.index = index
        self.window = window
    }

    /// The page that is on screen, not an address typed, loading or held.
    /// Never a name or password written into the address (user:password@).
    /// Set, the tab goes there if it may (Scripting.go); if not, the script
    /// gets AppleScript's "access not allowed" and the tab stays as it was.
    @objc var url: String {
        get {
            guard let page = tab.pageAddress else { return "" }
            guard var parts = URLComponents(url: page, resolvingAgainstBaseURL: false), parts.user != nil || parts.password != nil
            else { return page.absoluteString }
            parts.user = nil
            parts.password = nil
            return parts.url?.absoluteString ?? ""
        }
        set {
            guard let refused = Scripting.go(tab, in: window, to: newValue) else { return }
            let command = NSScriptCommand.current()
            command?.scriptErrorNumber = Int(errAEWriteDenied)
            command?.scriptErrorString = refused
        }
    }
    /// That page's title. The tab's own is emptied as soon as a load starts;
    /// the page's stays until the next one has arrived, as the address does.
    @objc var name: String {
        if tab.committed != nil, let page = tab.built { return page.title ?? "" }
        return tab.title
    }

    override var objectSpecifier: NSScriptObjectSpecifier? {
        guard let window, let container = window.objectSpecifier,
              let description = container.keyClassDescription
        else { return nil }
        return NSIndexSpecifier(
            containerClassDescription: description,
            containerSpecifier: container, key: "scriptTabs", index: index
        )
    }
}

extension NSWindow {
    /// Its own browser's tabs, or a small window's one page, private ones
    /// left out. Any other window — Settings, a panel — has none.
    @MainActor @objc var scriptTabs: [ScriptTab] {
        Scripting.shown(in: self).enumerated().map { ScriptTab($0.element, index: $0.offset, in: self) }
    }

    /// The tab in front, unless it is private.
    @MainActor @objc var scriptCurrentTab: ScriptTab? {
        Scripting.front(of: self).map { ScriptTab($0.tab, index: $0.index, in: self) }
    }

    /// The name of the space the window shows, or the one a small window's
    /// page loaded with (see Scripting.front).
    @MainActor @objc var scriptSpace: String? {
        Scripting.front(of: self)?.space
    }

    /// The name of the profile the window is in: Personal's, while it is the
    /// only one.
    @MainActor @objc var scriptProfile: String? {
        Scripting.front(of: self)?.profile.map { Profiles.shared.profile($0).name }
    }
}

/// A profile as a script sees it: its name, and an id that stays the same
/// through a rename (`profile id "…"`).
@MainActor
@objc(ScriptProfile)
final class ScriptProfile: NSObject {
    let profileID: UUID

    init(_ id: UUID) { profileID = id }

    @objc var uniqueID: String { profileID.uuidString }
    @objc var name: String { Profiles.shared.profile(profileID).name }

    override var objectSpecifier: NSScriptObjectSpecifier? {
        guard let app = NSScriptClassDescription(for: NSApplication.self) else { return nil }
        return NSUniqueIDSpecifier(containerClassDescription: app, containerSpecifier: nil,
                                   key: "scriptProfiles", uniqueID: uniqueID)
    }
}

extension NSApplication {
    /// Every profile, in File › Profile's order.
    @MainActor @objc var scriptProfiles: [ScriptProfile] {
        Profiles.shared.list.map { ScriptProfile($0.id) }
    }

    /// `profile "Work"` and `profile id "…"`, which Cocoa scripting asks
    /// for by these names; nil is AppleScript's "Can't get profile".
    @MainActor @objc(valueInScriptProfilesWithName:)
    func scriptProfile(named name: String) -> ScriptProfile? {
        Profiles.shared.list.first { $0.name == name }.map { ScriptProfile($0.id) }
    }

    @MainActor @objc(valueInScriptProfilesWithUniqueID:)
    func scriptProfile(id: String) -> ScriptProfile? {
        Profiles.shared.list.first { $0.id.uuidString == id.uppercased() }.map { ScriptProfile($0.id) }
    }

    /// The profile of the window in front, the one File › Profile ticks;
    /// missing value when its tab in front is private, as a window's
    /// `profile` is. Set to a profile, or to a profile's name or id, it does
    /// what choosing that profile in File › Profile does. One that isn't
    /// there is AppleScript's "Can't get" error, and nothing changes.
    @MainActor @objc var scriptCurrentProfile: Any? {
        get {
            guard let browser = Browsers.front, browser.active?.shy != true else { return nil }
            return ScriptProfile(browser.profileID)
        }
        set {
            guard let id = Scripting.profileID(for: newValue) else {
                let command = NSScriptCommand.current()
                command?.scriptErrorNumber = Int(errAENoSuchObject)
                command?.scriptErrorString = (newValue as? String).map { "Can't get profile \"\($0)\"." } ?? "Can't get that profile."
                return
            }
            Browsers.open(profile: id)
        }
    }
}

@MainActor
enum Scripting {
    /// The profile a script means: a profile it got, or one's id or name
    /// (the id first, then the name as typed, then in any case).
    static func profileID(for value: Any?) -> UUID? {
        let list = Profiles.shared.list
        if let profile = value as? ScriptProfile {
            return list.contains { $0.id == profile.profileID } ? profile.profileID : nil
        }
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        if let id = UUID(uuidString: text), list.contains(where: { $0.id == id }) { return id }
        return (list.first { $0.name == text } ?? list.first { $0.name.caseInsensitiveCompare(text) == .orderedSame })?.id
    }

    /// Sends a tab a script named to `text`, as `set URL of tab …` asks:
    /// with the switch on, in a browser window that isn't private (never a
    /// small window's page), a tab the script can still see, and an http or
    /// https address with a host, or about:blank. Anything else is refused
    /// before the tab is touched, and its reason is what the script is told.
    @discardableResult
    static func go(_ tab: Tab, in window: NSWindow?, to text: String) -> String? {
        if let refused = refusal(tab, in: window, to: text) { return refused }
        if let url = address(text) { tab.go(to: url) }
        return nil
    }

    /// Why `go` would refuse, or nil when it would go.
    static func refusal(_ tab: Tab, in window: NSWindow?, to text: String) -> String? {
        guard let window, LittleWindow.owning(window) == nil, let browser = Browsers.browser(for: window)
        else { return "Only a browser window's tabs can be sent somewhere." }
        guard browser.prefs.scriptsSetAddress
        else { return "Turn on Settings › Developer › Let scripts change a tab's address first." }
        guard !browser.privateWindow, !tab.shy, shown(in: window).contains(where: { $0 === tab })
        else { return "Can't get that tab." }
        guard address(text) != nil else { return "Only an http or https address, or about:blank." }
        return nil
    }

    /// What a script may send a tab to: http or https with a host, or
    /// about:blank; never javascript:, file:, data: or Search's own pages.
    static func address(_ text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.lowercased() == "about:blank" { return URL(string: "about:blank") }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host(), !host.isEmpty
        else { return nil }
        return url
    }

    /// The tabs a script may see in a window: its browser's, or a small
    /// window's page, without the private ones.
    static func shown(in window: NSWindow) -> [Tab] {
        (LittleWindow.owning(window).map { [$0.tab] } ?? Browsers.browser(for: window)?.tabs ?? []).filter { !$0.shy }
    }

    /// A window's tab in front, with its place among the ones shown, the
    /// name of its space, and its profile; nil for a window that is neither a
    /// browser's nor a small window, or whose tab in front is private, so
    /// `space` and `profile` never reveal one (#836). A small window whose
    /// space was deleted since has its page, but no space or profile.
    static func front(of window: NSWindow) -> (tab: Tab, index: Int, space: String?, profile: UUID?)? {
        if let little = LittleWindow.owning(window) {
            guard !little.tab.shy else { return nil }
            // The space its page loaded with, never the one on screen in
            // the window in front; `profile` is that space's.
            let space = Spaces.known[little.loadedSpace]
            return (little.tab, 0, space?.name, space?.profileID)
        }
        guard let browser = Browsers.browser(for: window), let active = browser.active, !active.shy,
              let index = shown(in: window).firstIndex(where: { $0 === active })
        else { return nil }
        // With spaces off, the space is the profile's first, whose tabs and
        // sign-ins the window has. Its name is read from `Spaces.known`: a
        // popup window never refreshes its own list, so it would keep a
        // space's old name after a rename.
        return (active, index, Spaces.known[browser.spaceID]?.name ?? browser.space.name, browser.profileID)
    }
}
