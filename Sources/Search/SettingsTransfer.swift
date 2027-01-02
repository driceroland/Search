import AppKit
import UniformTypeIdentifiers

/// A settings file carries the choices that make sense on another Mac.
/// Use the live setters on import so every open window sees the changes.
struct SettingsTransfer: Codable, Equatable {
    static let fileFormat = "search-settings"
    static let byteLimit = 1024 * 1024

    var format = SettingsTransfer.fileFormat
    var version = 1
    var look: String?
    var sidebar: Bool?
    var sidebarPosition: String?
    var sidebarHides: Bool?
    var roomyTabs: Bool?
    var showsGroupColourBelowTabs: Bool?
    var compactTabStrip: Bool?
    var navigationOnLeft: Bool?
    var showsBookmarksBar: Bool?
    var newTabPosition: String?
    var newTabAfterCurrent: Bool?
    var groupsCommandLinks: Bool?
    var sleepsTabs: Bool?
    var blocksAdsAndTrackers: Bool?
    var removesClickIDs: Bool?
    var sendsPrivacySignal: Bool?
    var usesCustomFilters: Bool?
    var customFilters: String?
    var filterSubscriptions: [String]?

    // Optional additions keep version 1 files readable in both directions.
    var layout: Layout?

    struct Layout: Codable, Equatable {
        var switches: [String: Bool]?
        var sideIcons: Bool?
        var sideWidth: CGFloat?
        var sidePanelWidth: CGFloat?
        var pinSize: String?
        var pinCorner: String?
        var addressWidth: String?
        var addressPlace: String?
        var glassStyle: String?
        var glassGrain: Double?
        var glassClear: Double?
        var homeTheme: String?
        var homeTuning: HomeTuning?

        // The same allowlist drives both directions. Never read arbitrary
        // defaults or treat a file key as a preference name.
        @MainActor private static let choices: [String: (title: String, path: ReferenceWritableKeyPath<Preferences, Bool>)] = [
            "slidesColumn": ("Slide the column in and out", \.slidesColumn),
            "roomySquares": ("Bigger pinned squares", \.roomySquares),
            "doorsUp": ("Column buttons at the top", \.doorsUp),
            "evenHelm": ("Space out back, forward and reload", \.evenHelm),
            "columnStill": ("Move the window by its top only", \.columnStill),
            "extensionsAtAddress": ("Extensions by the address", \.extensionsAtAddress),
            "extensionsAtTop": ("Extensions at the top", \.extensionsAtTop),
            "foldButton": ("Sidebar button", \.foldButton),
            "arcSidebar": ("Arc-style sidebar", \.arcSidebar),
            "foldsToIcons": ("Fold the column to icons", \.foldsToIcons),
            "iconCrossInMiddle": ("Close button in the middle of the icon", \.iconCrossInMiddle),
            "iconCrossOnEvery": ("Close button on every tab", \.iconCrossOnEvery),
            "iconBookmarks": ("Bookmarks in the column of icons", \.iconBookmarks),
            "openedIconPills": ("Opened icons as one pill per tab", \.openedIconPills),
            "foldStaysPut": ("Only ⌘S brings the folded column back", \.foldStaysPut),
            "narrowsToIcons": ("Narrow the column to icons", \.narrowsToIcons),
            "stripHelm": ("Back, forward and reload in the strip", \.stripHelm),

            "cards": ("Page cards", \.cards),
            "cardsInFullScreen": ("Keep the card in full screen", \.cardsInFullScreen),
            "floatingColumn": ("Float the hidden column as a card", \.floatingColumn),
            "lightsInFullScreen": ("Window buttons beside full-screen tabs", \.lightsInFullScreen),
            "menuBarOverPage": ("Menu bar over the full-screen page", \.menuBarOverPage),
            "squareFolded": ("Square corners with the column folded", \.squareFolded),
            "scrollbarsFade": ("Fade scroll bars after scrolling", \.scrollbarsFade),
            "glass": ("Glass", \.glass),
            "glassPages": ("Pages on the glass", \.glassPages),
            "liquidTabs": ("Liquid Glass tab", \.liquidTabs),
            "liquidPins": ("Glass on pinned squares", \.liquidPins),

            "addressLine": ("Always show the address bar", \.addressLine),
            "siteOnlyAddress": ("Show only the site in the address bar", \.siteOnlyAddress),
            "pageColourAddress": ("Page colour in the address bar", \.pageColourAddress),
            "paneToolbars": ("Toolbar on each split page", \.paneToolbars),
            "lightsAtLeft": ("Window buttons at the top left", \.lightsAtLeft),
            "panelToolbarBeside": ("Toolbar beside the Side Panel", \.panelToolbarBeside),
            "panelToolbar": ("Side Panel toolbar", \.panelToolbar),
            "floatingAddressOnCommand": ("Floating address field on ⌘L", \.floatingAddressOnCommand),
            "floatingAddressOnClick": ("Floating field on address click", \.floatingAddressOnClick),
            "hidesBack": ("Hide Back", \.hidesBack),
            "hidesForward": ("Hide Forward", \.hidesForward),
            "hidesReload": ("Hide Reload", \.hidesReload),
            "hidesExtensionsDoor": ("Hide the extensions button", \.hidesExtensionsDoor),
            "hidesBookmarksDoor": ("Hide the bookmarks button", \.hidesBookmarksDoor),
            "hidesProfileDoor": ("Hide the profile button", \.hidesProfileDoor),
            "showsHistoryDoor": ("Show the history button", \.showsHistoryDoor),
            "hidesNewTabRow": ("Hide the new tab row", \.hidesNewTabRow),
            "newTabRowOnTop": ("New tab row at the top", \.newTabRowOnTop),

            "showsTabShortcuts": ("Tab numbers while ⌘ is held", \.showsTabShortcuts),
            "showsTabMemory": ("Tab memory on hover", \.showsTabMemory),
            "showsReading": ("Reading progress", \.showsReading),
            "showsPinCounts": ("Unread counts on pins", \.showsPinCounts),
            "showsLoadingLine": ("Loading line above the page", \.showsLoadingLine),
            "tabPreviews": ("Tab previews", \.tabPreviews),
            "pinColours": ("Pin colours", \.pinColours),
            "listsPins": ("Pins as a list", \.listsPins),
            "listedPinsTiles": ("Tiles for listed pins", \.listedPinsTiles),
            "spaceButtons": ("Space buttons", \.spaceButtons),
            "spaceDots": ("Space dots", \.spaceDots),
            "spacePlus": ("Add space button", \.spacePlus),
            "spaceHeading": ("Space heading", \.spaceHeading),
            "collapseSpacePins": ("Collapse space bookmarks and pins", \.collapseSpacePins),
            "spreadDoor": ("Spaces overview button", \.spreadDoor),
            "bookmarksInSidebar": ("Bookmarks in the sidebar", \.bookmarksInSidebar),
            "sideBookmarksReuse": ("Sidebar bookmarks go to their open tab", \.sideBookmarksReuse),
            "bookmarksNewTabOnly": ("Bookmarks on new tabs only", \.bookmarksNewTabOnly),
            "bookmarksIconsOnly": ("Bookmarks as icons", \.bookmarksIconsOnly),

            "floatingNewTab": ("Floating new tab", \.floatingNewTab),
            "fieldOnWindow": ("Address field on the window", \.fieldOnWindow),
            "newTabFieldHigh": ("New tab field higher up", \.newTabFieldHigh),
            "fieldHidesPage": ("Hide the page behind the field", \.fieldHidesPage),
            "homeThemeBehindSidebar": ("Home theme behind the sidebar", \.homeThemeBehindSidebar),
        ]

        @MainActor static func capture(_ prefs: Preferences) -> Self {
            Self(switches: choices.mapValues { prefs[keyPath: $0.path] },
                 // Save the chosen layout even while ⌘S has it reversed.
                 sideIcons: prefs.sideIcons != prefs.iconsTurnedByFold,
                 sideWidth: prefs.sideWidth, sidePanelWidth: prefs.sidePanelWidth,
                 pinSize: prefs.pinSize.rawValue, pinCorner: prefs.pinCorner.rawValue,
                 addressWidth: prefs.addressWidth.rawValue, addressPlace: prefs.addressPlace.rawValue,
                 glassStyle: prefs.glassStyle.rawValue, glassGrain: prefs.glassGrain,
                 glassClear: prefs.glassClear,
                 homeTheme: prefs.homeTheme == .custom ? nil : prefs.homeTheme.rawValue,
                 homeTuning: prefs.homeTuning)
        }

        @MainActor func apply(to prefs: Preferences) {
            let plan = Plan(prefs)
            prepare(plan)
            plan.apply()
        }

        @MainActor fileprivate func prepare(_ plan: Plan) {
            for (name, choice) in Self.choices {
                if let value = switches?[name], plan.prefs[keyPath: choice.path] != value {
                    plan.set(choice.title, choice.path, value)
                }
            }
            if let sideIcons {
                let prefs = plan.prefs
                // Import clears a temporary fold even when the icons are already showing.
                if prefs.iconsTurnedByFold { plan.changes.append("Clear the temporary column fold") }
                plan.actions.append { prefs.iconsTurnedByFold = false }
                plan.set("Icons only", \.sideIcons, sideIcons)
            }
            if let sideWidth, (Metrics.sideMin...Metrics.sideMax).contains(sideWidth) {
                plan.set("Column width", \.sideWidth, sideWidth) { "\($0.formatted()) pt" }
            }
            if let sidePanelWidth, Preferences.sidePanelWidths.contains(sidePanelWidth) {
                plan.set("Side Panel width", \.sidePanelWidth, sidePanelWidth) { "\($0.formatted()) pt" }
            }
            plan.set("Pinned square size", \.pinSize, pinSize.flatMap(PinSize.init(rawValue:))) { $0.title }
            plan.set("Pinned square corners", \.pinCorner, pinCorner.flatMap(PinCorner.init(rawValue:))) { $0.title }
            plan.set("Address width", \.addressWidth, addressWidth.flatMap(AddressWidth.init(rawValue:))) { $0.title }
            plan.set("Address position", \.addressPlace, addressPlace.flatMap(AddressPlace.init(rawValue:))) { $0.title }
            plan.set("Glass style", \.glassStyle, glassStyle.flatMap(GlassStyle.init(rawValue:))) { $0.title }
            if let glassGrain, (0...1).contains(glassGrain) {
                plan.set("Glass grain", \.glassGrain, glassGrain) { $0.formatted(.percent) }
            }
            if let glassClear, (0...1).contains(glassClear) {
                plan.set("Glass clarity", \.glassClear, glassClear) { $0.formatted(.percent) }
            }
            if let theme = homeTheme.flatMap(HomeTheme.init(rawValue:)), [.off, .solid, .gradient].contains(theme) {
                plan.set("Home theme", \.homeTheme, theme) { $0.title }
            }
            if let tuning = homeTuning, (0...360).contains(tuning.angle),
               [tuning.intensity, tuning.density, tuning.scale, tuning.fieldClarity].allSatisfy({ (0...1).contains($0) }),
               [tuning.solid, tuning.gradientA, tuning.gradientB].allSatisfy({
                   $0.count == 7 && $0.first == "#" && $0.dropFirst().allSatisfy(\.isHexDigit)
               }) {
                if plan.prefs.homeTuning != tuning { plan.changes.append("Replace Home colours and theme adjustments") }
                plan.actions.append { [prefs = plan.prefs] in prefs.homeTuning = tuning }
            }
        }
    }

    private struct Header: Decodable {
        let format: String
    }

    /// Only a file that names this format is ours. Other JSON files go
    /// through Bring Things Over's usual spaces and history readers.
    static func read(_ file: URL) throws -> Self? {
        guard file.pathExtension.lowercased() == "json",
              let data = try? ImportRead.data(file, limit: byteLimit) else { return nil }
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data), header.format == fileFormat else { return nil }
        let transfer = try decoder.decode(Self.self, from: data)
        guard transfer.version == 1 else { throw FileError.version }
        return transfer
    }

    func write(to file: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(self)
        guard data.count <= Self.byteLimit else { throw FileError.size }
        try data.write(to: file, options: .atomic)
    }

    @MainActor
    static func capture(_ prefs: Preferences, filters: CustomFilters, includeFilters: Bool) -> Self {
        Self(look: prefs.look.rawValue, sidebar: prefs.sidebar, sidebarPosition: prefs.sidePosition.rawValue,
             sidebarHides: prefs.sideHides, roomyTabs: prefs.roomyTabs,
             showsGroupColourBelowTabs: prefs.showsGroupColourBelowTabs, compactTabStrip: prefs.compactStrip,
             navigationOnLeft: prefs.navigationLeft, showsBookmarksBar: prefs.bookmarksBar,
             newTabPosition: prefs.newTabPlace.rawValue,
             newTabAfterCurrent: prefs.newTabAfterCurrent, groupsCommandLinks: prefs.groupsCommandLinks,
             sleepsTabs: prefs.sleepsTabs,
             blocksAdsAndTrackers: prefs.shielded, removesClickIDs: prefs.removesClickIDs,
             sendsPrivacySignal: prefs.sendsPrivacySignal, usesCustomFilters: includeFilters ? filters.enabled : nil,
             customFilters: includeFilters ? filters.myFilters : nil,
             filterSubscriptions: includeFilters ? filters.lists : nil,
             layout: Layout.capture(prefs))
    }

    /// The protections on now that the file would turn off, named in the
    /// question before anything is applied: a file from someone else can't
    /// switch them off unseen.
    @MainActor
    func turnsOff(_ prefs: Preferences, filters: CustomFilters) -> [String] {
        var off: [String] = []
        if prefs.shielded, blocksAdsAndTrackers == false { off.append("Block ads and trackers") }
        if prefs.removesClickIDs, removesClickIDs == false { off.append("Remove click trackers from links") }
        if prefs.sendsPrivacySignal, sendsPrivacySignal == false { off.append("Tell sites not to sell or share your data") }
        if filters.enabled, usesCustomFilters == false { off.append("your custom filters") }
        return off
    }

    /// Whether rules you wrote yourself go, for the file's.
    func replacesRules(_ mine: String) -> Bool {
        guard let customFilters else { return false }
        return !mine.isEmpty && customFilters != mine
    }

    func newSubscriptions(excluding existing: [String]) -> [URL] {
        var seen = Set(existing.compactMap(CustomFilters.subscriptionURL))
        return (filterSubscriptions ?? []).compactMap(CustomFilters.subscriptionURL).filter {
            seen.insert($0).inserted
        }
    }

    @MainActor
    func apply(to prefs: Preferences, filters: CustomFilters, addSubscriptions: Bool) {
        plan(for: prefs, filters: filters).apply(addSubscriptions: addSubscriptions)
    }

    /// The review and the writes share one set of validators. Building
    /// this list never changes a preference or starts a filter download.
    @MainActor final class Plan {
        fileprivate let prefs: Preferences
        fileprivate(set) var changes: [String] = []
        fileprivate var actions: [() -> Void] = []
        fileprivate var applyFilters: ((Bool) -> Void)?

        fileprivate init(_ prefs: Preferences) { self.prefs = prefs }

        fileprivate func set<T: Equatable>(_ name: String, _ path: ReferenceWritableKeyPath<Preferences, T>,
                                          _ value: T?, show: (T) -> String) {
            guard let value else { return }
            let old = prefs[keyPath: path]
            if old != value { changes.append("\(name)   \(show(old)) → \(show(value))") }
            actions.append { [prefs] in prefs[keyPath: path] = value }
        }

        fileprivate func set(_ name: String, _ path: ReferenceWritableKeyPath<Preferences, Bool>, _ value: Bool?) {
            set(name, path, value) { $0 ? "On" : "Off" }
        }

        func apply(addSubscriptions: Bool = false) {
            for action in actions { action() }
            applyFilters?(addSubscriptions)
        }
    }

    @MainActor
    func plan(for prefs: Preferences, filters: CustomFilters) -> Plan {
        let plan = Plan(prefs)
        layout?.prepare(plan)
        plan.set("Appearance", \.look, look.flatMap(Look.init(rawValue:))) { $0.title }
        plan.set("Vertical tabs", \.sidebar, sidebar)
        plan.set("Column position", \.sidePosition, sidebarPosition.flatMap(SidebarPosition.init(rawValue:))) { $0.rawValue.capitalized }
        plan.set("Hide the column", \.sideHides, sidebarHides)
        plan.set("Roomier tabs", \.roomyTabs, roomyTabs)
        plan.set("Group colour below tabs", \.showsGroupColourBelowTabs, showsGroupColourBelowTabs)
        plan.set("Compact tab strip", \.compactStrip, compactTabStrip)
        plan.set("Navigation on the left", \.navigationLeft, navigationOnLeft)
        plan.set("Bookmarks bar", \.bookmarksBar, showsBookmarksBar)
        plan.set("New tabs", \.newTabPlace, newTabPosition.flatMap(NewTabPlace.init(rawValue:))) { $0.rawValue.capitalized }
        plan.set("New tab after the current one", \.newTabAfterCurrent, newTabAfterCurrent)
        plan.set("Group links opened with ⌘", \.groupsCommandLinks, groupsCommandLinks)
        plan.set("Sleep unused tabs", \.sleepsTabs, sleepsTabs)
        plan.set("Block ads and trackers", \.shielded, blocksAdsAndTrackers)
        plan.set("Remove click trackers", \.removesClickIDs, removesClickIDs)
        plan.set("Privacy signal", \.sendsPrivacySignal, sendsPrivacySignal)
        if let usesCustomFilters, filters.enabled != usesCustomFilters {
            plan.changes.append(usesCustomFilters ? "Turn on custom filters" : "Turn off custom filters")
        }
        if let customFilters, filters.myFilters != customFilters {
            plan.changes.append(customFilters.isEmpty ? "Clear custom rules"
                : filters.myFilters.isEmpty ? "Add custom rules" : "Replace custom rules")
        }
        plan.changes.sort()
        plan.applyFilters = { addSubscriptions in
            if usesCustomFilters == false { filters.setEnabled(false) }
            if let customFilters { filters.save(customFilters) }
            if addSubscriptions { filters.add(newSubscriptions(excluding: filters.lists)) }
            if usesCustomFilters == true { filters.setEnabled(true) }
        }
        return plan
    }

    /// Keep the warning and the opt-in outside the scrolling list.
    @MainActor
    static func review(_ changes: [String], subscriptions: NSButton?) -> NSView? {
        guard !changes.isEmpty || subscriptions != nil else { return nil }
        let width: CGFloat = 372
        let box = NSView()
        var height: CGFloat = 0
        if let subscriptions {
            subscriptions.sizeToFit()
            box.addSubview(subscriptions)
            height = subscriptions.frame.height + 8
        }
        if !changes.isEmpty {
            let text = NSTextField(wrappingLabelWithString: changes.joined(separator: "\n"))
            let style = NSMutableParagraphStyle()
            style.paragraphSpacing = 7
            text.attributedStringValue = NSAttributedString(string: text.stringValue, attributes: [
                .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.labelColor, .paragraphStyle: style
            ])
            text.preferredMaxLayoutWidth = width - 20
            text.frame.size = NSSize(width: width - 20, height: ceil(text.intrinsicContentSize.height))
            let scroll = NSScrollView(frame: NSRect(x: 0, y: height, width: width, height: min(200, text.frame.height)))
            scroll.drawsBackground = false
            scroll.hasVerticalScroller = true
            scroll.autohidesScrollers = true
            scroll.documentView = text
            box.addSubview(scroll)
            height += scroll.frame.height
        }
        box.setFrameSize(NSSize(width: width, height: height))
        return box
    }

    enum FileError: LocalizedError {
        case size, version

        var errorDescription: String? {
            switch self {
            case .size: return "The settings file is larger than 1 MB."
            case .version: return "This settings file needs a newer version of Search."
            }
        }
    }
}

extension Browser {
    func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.prompt = "Import"
        panel.message = "Choose a Search Settings JSON file to review before importing."
        let open: (NSApplication.ModalResponse) -> Void = { [weak self] result in
            guard result == .OK, let file = panel.url, let self else { return }
            if !self.takeSettingsFile(file) {
                self.announce("Choose a Search settings file (.json) up to 1 MB.")
            }
        }
        if let window { panel.beginSheetModal(for: window, completionHandler: open) } else { open(panel.runModal()) }
    }

    func exportSettings() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Search Settings.json"
        panel.message = "Save layout, tab, privacy and ad blocking choices. Custom rules and subscription addresses may contain private information."
        let includeFilters = NSButton(checkboxWithTitle: "Include custom rules and subscription addresses", target: nil, action: nil)
        includeFilters.sizeToFit()
        panel.accessoryView = includeFilters
        let save: (NSApplication.ModalResponse) -> Void = { [weak self] result in
            guard result == .OK, let file = panel.url, let self else { return }
            do {
                let settings = SettingsTransfer.capture(self.prefs, filters: .shared, includeFilters: includeFilters.state == .on)
                try settings.write(to: file)
                self.announce("Settings exported", file: file)
            } catch {
                self.announce("Couldn't save settings: \(error.localizedDescription)")
            }
        }
        if let window { panel.beginSheetModal(for: window, completionHandler: save) } else { save(panel.runModal()) }
    }

    /// True once the selected file has identified itself as Search settings.
    func takeSettingsFile(_ file: URL) -> Bool {
        do {
            guard let transfer = try SettingsTransfer.read(file) else { return false }
            let filters = CustomFilters.shared
            let subscriptions = transfer.newSubscriptions(excluding: filters.lists)
            let plan = transfer.plan(for: prefs, filters: filters)
            let alert = NSAlert()
            alert.messageText = "Import Search settings?"
            alert.informativeText = plan.changes.isEmpty ? "Your settings already match the supported choices in this file."
                : "Review the changes before importing."
            // Your own rules lost: said above the list, not somewhere in it.
            if transfer.replacesRules(filters.myFilters) {
                alert.informativeText += " Custom rules from the file replace your current rules."
            }
            let off = transfer.turnsOff(prefs, filters: filters)
            if !off.isEmpty {
                alert.informativeText += " It turns off: \(off.joined(separator: ", "))."
            }
            let addLists = NSButton(checkboxWithTitle: "Add filter subscriptions (\(subscriptions.count))", target: nil, action: nil)
            alert.accessoryView = SettingsTransfer.review(plan.changes, subscriptions: subscriptions.isEmpty ? nil : addLists)
            if !subscriptions.isEmpty {
                alert.informativeText += " These subscriptions will download rules from their providers when custom filters are on."
            }
            alert.addButton(withTitle: "Import")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn {
                plan.apply(addSubscriptions: addLists.state == .on)
                announce("Settings imported")
            }
        } catch {
            announce("Couldn't import settings: \(error.localizedDescription)")
        }
        return true
    }
}
