import Foundation

/// Only these typed setters can be reached through either file reader.
/// The Settings index also contains actions, machine state and grants.
@MainActor
enum SettingsCatalog {
    typealias Entry = SettingsDocument.Entry
    typealias Value = SettingsDocument.Value

    struct Field {
        let id: String
        let title: String
        let protection: Bool
        let read: (Preferences) -> Value
        let accepts: (Value) -> Bool
        let write: (Preferences, Value) -> Void
    }

    private static func field<T>(_ id: String, _ title: String,
                                 _ path: ReferenceWritableKeyPath<Preferences, T>, protection: Bool = false,
                                 encode: @escaping (T) -> Value, decode: @escaping (Value) -> T?) -> Field {
        Field(id: id, title: title, protection: protection,
              read: { encode($0[keyPath: path]) }, accepts: { decode($0) != nil },
              write: { prefs, value in
                  if let decoded = decode(value) { prefs[keyPath: path] = decoded }
              })
    }

    private static func flag(_ id: String, _ title: String, _ path: ReferenceWritableKeyPath<Preferences, Bool>,
                             protection: Bool = false) -> Field {
        field(id, title, path, protection: protection, encode: Value.toggle) {
            guard case .toggle(let on) = $0 else { return nil }
            return on
        }
    }

    private static func choice<T: RawRepresentable>(_ id: String, _ title: String,
                                                     _ path: ReferenceWritableKeyPath<Preferences, T>) -> Field
    where T.RawValue == String {
        field(id, title, path, encode: { .option($0.rawValue) }) {
            guard case .option(let raw) = $0 else { return nil }
            return T(rawValue: raw)
        }
    }

    private static func number<T: BinaryFloatingPoint>(_ id: String, _ title: String,
                                                       _ path: ReferenceWritableKeyPath<Preferences, T>,
                                                       _ range: ClosedRange<T>) -> Field {
        field(id, title, path, encode: { .number(Double($0)) }) {
            guard case .number(let n) = $0, n.isFinite, range.contains(T(n)) else { return nil }
            return T(n)
        }
    }

    // A sender supplies values, never key paths. Only a switch actually
    // shipped in this build can be discovered. A new ordinary switch in
    // SettingsIndex needs no matching entry here.
    static let fields: [Field] = custom + SettingsIndex.items.compactMap { automatic($0) }

    /// Settings that grant access, affect data retention, change the network
    /// destination or control another app stay on this Mac. No protection
    /// switch can enter without its own review policy below (#845).
    private static let localGroups: Set<String> = [
        "devices", "downloads", "search", "passwords", "apple", "forms",
        "blocking", "permissions", "clear", "anywhere", "updates", "news", "developer", "extensions"
    ]
    private static let localKeys: Set<String> = [
        "agents", "bench", "handoff", "passkeys", "spaces", "quit.confirm", "markdown.local",
        "tabs.newPrivate", "tabs.privateWindow", "tabs.closeGroupedTabs", "tabs.closeWindowWithPage",
        "tabs.sleep.selfSaving", "tabs.copySelectedAddresses", "tabs.tidy", "tabs.mirror", "tabs.livePages",
        "tabs.closeUnderField", "tabs.clearKeepsFront", "pins.sameTab", "keys.singleNavigation",
        "pins.crossDeletes", "links.ask", "links.little.tabs", "spaces.links", "pages.capture.copyOnly",
        "autocorrect", "inlinePredictions", "keys.backspaceBack", "notifications.ask",
        "shield", "whatsnew.note", "motion.downloads"
    ]
    private static let localDomains: Set<String> = [
        "downloads", "search", "passwords", "update", "updates", "developer", "agents", "bench",
        "sync", "icloud", "profiles", "sites", "privacy", "shield", "launcher", "optin", "passkeys",
        "extensions", "proxy", "network", "permissions", "notifications", "ai", "credentials"
    ]

    static func automatic(_ item: SettingsItem) -> Field? {
        guard let toggle = item.toggle, item.keys.count == 1, let key = item.keys.first,
              item.kind == .control, !item.findOnly, !localGroups.contains(item.group),
              SettingsIndex.group(item.group) != nil, !key.isEmpty,
              !localKeys.contains(key), !localDomains.contains(String(key.prefix { $0 != "." })),
              !Retired.switches.contains(where: { $0.key == key }) else { return nil }
        return flag(key, item.title, toggle())
    }

    /// Composite controls, bounded values, and switches with extra review.
    private static let custom: [Field] = [
        choice("pages.120.mode", "Page frame rate", \.fastPages),
        choice(TabKeyPins.key, "Pins counted by tab shortcuts", \.tabKeyPins),
        choice(SleepPace.key, "Tab sleep timing", \.sleepPace),
        flag("tabs.address", "Show the page address in tabs", \.showsAddress),
        choice("look", "Appearance", \.look),
        choice("window.glass.style", "Glass style", \.glassStyle),
        number("window.glass.clear", "Glass transparency", \.glassClear, 0...1),
        number("window.glass.grain", "Glass grain", \.glassGrain, 0...1),
        flag("layout.cards", "Cards", \.cards),
        flag("home.theme.behindSidebar", "Home background behind the sidebar", \.homeThemeBehindSidebar),
        flag("sidebar", "Vertical tabs", \.sidebar),
        choice("sidebar.position", "Sidebar position", \.sidePosition),
        number("sidebar.width", "Sidebar width", \.sideWidth, Metrics.sideMin...Metrics.sideMax),
        number("sidepanel.width", "Side panel width", \.sidePanelWidth, Preferences.sidePanelWidths),
        flag(Preferences.arcSidebarKey, "Arc-style sidebar", \.arcSidebar),
        flag("sidebar.roomy", "Roomier tabs", \.roomyTabs),
        flag("sidebar.roomy.squares", "Roomier pinned squares", \.roomySquares),
        choice(Preferences.pinSizeKey, "Pinned square size", \.pinSize),
        choice(Preferences.pinCornerKey, "Pinned square corners", \.pinCorner),
        // A temporary ⌘S turn isn't the layout chosen in Settings (#1882).
        Field(id: "sidebar.icons", title: "Icons only", protection: false,
              read: { .toggle($0.sideIcons != $0.iconsTurnedByFold) },
              accepts: { if case .toggle = $0 { return true }; return false },
              write: { prefs, value in
                  guard case .toggle(let on) = value else { return }
                  if prefs.iconsTurnedByFold { prefs.turnIconsByFold() }
                  prefs.sideIcons = on
              }),
        flag("sidebar.narrowIcons", "Icons in a narrow sidebar", \.narrowsToIcons),
        flag("sidebar.narrowIcons.helm", "Navigation in a narrow sidebar", \.stripHelm),
        flag("sidebar.doorsUp", "Tools at the top", \.doorsUp),
        flag("sidebar.evenHelm", "Evenly spaced navigation buttons", \.evenHelm),
        flag("tabs.compact", "Compact tab strip", \.compactStrip),
        choice("address.width", "Address bar width", \.addressWidth),
        choice("address.place", "Address bar position", \.addressPlace),
        flag("extensions.atAddress", "Extensions by the address bar", \.extensionsAtAddress),
        flag("extensions.atTop", "Extensions at the top", \.extensionsAtTop),
        choice("tabs.newPlace", "New tab position", \.newTabPlace),
        flag("tabs.sleep", "Sleep unused tabs", \.sleepsTabs),
        flag("shield", "Block ads and trackers", \.shielded, protection: true),
        flag("privacy.clickIDs", "Remove click trackers from links", \.removesClickIDs, protection: true),
        flag("privacy.gpc", "Tell sites not to sell or share your data", \.sendsPrivacySignal, protection: true)
    ]

    /// The old JSON names never become defaults keys.
    static func convert(_ old: SettingsTransfer) -> [Entry] {
        var entries: [Entry] = []
        func add(_ id: String, _ value: Value?) {
            if let value { entries.append(Entry(id, value)) }
        }
        add("look", old.look.map(Value.option))
        add("sidebar", old.sidebar.map(Value.toggle))
        add("sidebar.position", old.sidebarPosition.map(Value.option))
        add("sidebar.hides", old.sidebarHides.map(Value.toggle))
        add("sidebar.roomy", old.roomyTabs.map(Value.toggle))
        add("tabs.groupColourBelow", old.showsGroupColourBelowTabs.map(Value.toggle))
        add("tabs.compact", old.compactTabStrip.map(Value.toggle))
        add("toolbar.left", old.navigationOnLeft.map(Value.toggle))
        add("bookmarks.bar", old.showsBookmarksBar.map(Value.toggle))
        add("tabs.newPlace", old.newTabPosition.map(Value.option))
        add("tabs.newAfterCurrent", old.newTabAfterCurrent.map(Value.toggle))
        add("tabs.groupCommandLinks", old.groupsCommandLinks.map(Value.toggle))
        add("tabs.sleep", old.sleepsTabs.map(Value.toggle))
        add("shield", old.blocksAdsAndTrackers.map(Value.toggle))
        add("privacy.clickIDs", old.removesClickIDs.map(Value.toggle))
        add("privacy.gpc", old.sendsPrivacySignal.map(Value.toggle))
        add("shield.custom", old.usesCustomFilters.map(Value.toggle))
        add("shield.myFilters", old.customFilters.map(Value.rules))
        add("shield.lists", old.filterSubscriptions.map(Value.subscriptions))
        return entries
    }
}
