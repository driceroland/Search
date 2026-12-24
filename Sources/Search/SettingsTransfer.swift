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
        @MainActor private static let choices: [String: ReferenceWritableKeyPath<Preferences, Bool>] = [
            "slidesColumn": \.slidesColumn,
            "roomySquares": \.roomySquares,
            "doorsUp": \.doorsUp,
            "evenHelm": \.evenHelm,
            "columnStill": \.columnStill,
            "extensionsAtAddress": \.extensionsAtAddress,
            "extensionsAtTop": \.extensionsAtTop,
            "foldButton": \.foldButton,
            "arcSidebar": \.arcSidebar,
            "foldsToIcons": \.foldsToIcons,
            "iconCrossInMiddle": \.iconCrossInMiddle,
            "iconCrossOnEvery": \.iconCrossOnEvery,
            "openedIconPills": \.openedIconPills,
            "foldStaysPut": \.foldStaysPut,
            "narrowsToIcons": \.narrowsToIcons,
            "stripHelm": \.stripHelm,

            "cards": \.cards,
            "cardsInFullScreen": \.cardsInFullScreen,
            "floatingColumn": \.floatingColumn,
            "lightsInFullScreen": \.lightsInFullScreen,
            "menuBarOverPage": \.menuBarOverPage,
            "squareFolded": \.squareFolded,
            "scrollbarsFade": \.scrollbarsFade,
            "glass": \.glass,
            "glassPages": \.glassPages,
            "liquidTabs": \.liquidTabs,
            "liquidPins": \.liquidPins,

            "addressLine": \.addressLine,
            "siteOnlyAddress": \.siteOnlyAddress,
            "pageColourAddress": \.pageColourAddress,
            "paneToolbars": \.paneToolbars,
            "panelToolbarBeside": \.panelToolbarBeside,
            "panelToolbar": \.panelToolbar,
            "floatingAddressOnCommand": \.floatingAddressOnCommand,
            "floatingAddressOnClick": \.floatingAddressOnClick,
            "hidesBack": \.hidesBack,
            "hidesForward": \.hidesForward,
            "hidesReload": \.hidesReload,
            "hidesExtensionsDoor": \.hidesExtensionsDoor,
            "hidesBookmarksDoor": \.hidesBookmarksDoor,
            "hidesProfileDoor": \.hidesProfileDoor,
            "hidesNewTabRow": \.hidesNewTabRow,
            "newTabRowOnTop": \.newTabRowOnTop,

            "showsTabShortcuts": \.showsTabShortcuts,
            "showsTabMemory": \.showsTabMemory,
            "showsReading": \.showsReading,
            "showsPinCounts": \.showsPinCounts,
            "showsLoadingLine": \.showsLoadingLine,
            "tabPreviews": \.tabPreviews,
            "pinColours": \.pinColours,
            "listsPins": \.listsPins,
            "listedPinsTiles": \.listedPinsTiles,
            "spaceButtons": \.spaceButtons,
            "spaceDots": \.spaceDots,
            "spacePlus": \.spacePlus,
            "spaceHeading": \.spaceHeading,
            "spreadDoor": \.spreadDoor,
            "bookmarksInSidebar": \.bookmarksInSidebar,
            "sideBookmarksReuse": \.sideBookmarksReuse,
            "bookmarksNewTabOnly": \.bookmarksNewTabOnly,
            "bookmarksIconsOnly": \.bookmarksIconsOnly,

            "floatingNewTab": \.floatingNewTab,
            "fieldOnWindow": \.fieldOnWindow,
            "newTabFieldHigh": \.newTabFieldHigh,
            "fieldHidesPage": \.fieldHidesPage,
            "homeThemeBehindSidebar": \.homeThemeBehindSidebar,
        ]

        @MainActor static func capture(_ prefs: Preferences) -> Self {
            Self(switches: choices.mapValues { prefs[keyPath: $0] },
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
            for (name, path) in Self.choices {
                if let value = switches?[name], prefs[keyPath: path] != value {
                    prefs[keyPath: path] = value
                }
            }
            if let sideIcons {
                prefs.iconsTurnedByFold = false
                prefs.sideIcons = sideIcons
            }
            if let sideWidth, (Metrics.sideMin...Metrics.sideMax).contains(sideWidth) { prefs.sideWidth = sideWidth }
            if let sidePanelWidth, Preferences.sidePanelWidths.contains(sidePanelWidth) { prefs.sidePanelWidth = sidePanelWidth }
            if let size = pinSize.flatMap(PinSize.init(rawValue:)) { prefs.pinSize = size }
            if let corner = pinCorner.flatMap(PinCorner.init(rawValue:)) { prefs.pinCorner = corner }
            if let width = addressWidth.flatMap(AddressWidth.init(rawValue:)) { prefs.addressWidth = width }
            if let place = addressPlace.flatMap(AddressPlace.init(rawValue:)) { prefs.addressPlace = place }
            if let style = glassStyle.flatMap(GlassStyle.init(rawValue:)) { prefs.glassStyle = style }
            if let glassGrain, (0...1).contains(glassGrain) { prefs.glassGrain = glassGrain }
            if let glassClear, (0...1).contains(glassClear) { prefs.glassClear = glassClear }
            if let theme = homeTheme.flatMap(HomeTheme.init(rawValue:)), [.off, .solid, .gradient].contains(theme) {
                prefs.homeTheme = theme
            }
            if let tuning = homeTuning, (0...360).contains(tuning.angle),
               [tuning.intensity, tuning.density, tuning.scale, tuning.fieldClarity].allSatisfy({ (0...1).contains($0) }),
               [tuning.solid, tuning.gradientA, tuning.gradientB].allSatisfy({
                   $0.count == 7 && $0.first == "#" && $0.dropFirst().allSatisfy(\.isHexDigit)
               }) {
                prefs.homeTuning = tuning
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

    func newSubscriptions(excluding existing: [String]) -> [URL] {
        var seen = Set(existing.compactMap(CustomFilters.subscriptionURL))
        return (filterSubscriptions ?? []).compactMap(CustomFilters.subscriptionURL).filter {
            seen.insert($0).inserted
        }
    }

    @MainActor
    func apply(to prefs: Preferences, filters: CustomFilters, addSubscriptions: Bool) {
        layout?.apply(to: prefs)
        if let look = look.flatMap(Look.init(rawValue:)) { prefs.look = look }
        if let sidebar { prefs.sidebar = sidebar }
        if let side = sidebarPosition.flatMap(SidebarPosition.init(rawValue:)) { prefs.sidePosition = side }
        if let sidebarHides { prefs.sideHides = sidebarHides }
        if let roomyTabs { prefs.roomyTabs = roomyTabs }
        if let showsGroupColourBelowTabs { prefs.showsGroupColourBelowTabs = showsGroupColourBelowTabs }
        if let compactTabStrip { prefs.compactStrip = compactTabStrip }
        if let navigationOnLeft { prefs.navigationLeft = navigationOnLeft }
        if let showsBookmarksBar { prefs.bookmarksBar = showsBookmarksBar }
        if let position = newTabPosition.flatMap(NewTabPlace.init(rawValue:)) { prefs.newTabPlace = position }
        if let newTabAfterCurrent { prefs.newTabAfterCurrent = newTabAfterCurrent }
        if let groupsCommandLinks { prefs.groupsCommandLinks = groupsCommandLinks }
        if let sleepsTabs { prefs.sleepsTabs = sleepsTabs }
        if let blocksAdsAndTrackers { prefs.shielded = blocksAdsAndTrackers }
        if let removesClickIDs { prefs.removesClickIDs = removesClickIDs }
        if let sendsPrivacySignal { prefs.sendsPrivacySignal = sendsPrivacySignal }
        if usesCustomFilters == false { filters.setEnabled(false) }
        if let customFilters { filters.save(customFilters) }
        if addSubscriptions { filters.add(newSubscriptions(excluding: filters.lists)) }
        if usesCustomFilters == true { filters.setEnabled(true) }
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
            let alert = NSAlert()
            alert.messageText = "Import Search settings?"
            alert.informativeText = "This replaces the layout, tab, privacy and ad blocking choices included in the file."
            if transfer.customFilters != nil {
                alert.informativeText += " Custom rules from the file replace your current rules."
            }
            let off = transfer.turnsOff(prefs, filters: filters)
            if !off.isEmpty {
                alert.informativeText += " It turns off: \(off.joined(separator: ", "))."
            }
            let addLists = NSButton(checkboxWithTitle: "Add filter subscriptions", target: nil, action: nil)
            if !subscriptions.isEmpty {
                addLists.sizeToFit()
                alert.accessoryView = addLists
                alert.informativeText += " These subscriptions will download rules from their providers when custom filters are on."
            }
            alert.addButton(withTitle: "Import")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn {
                transfer.apply(to: prefs, filters: filters, addSubscriptions: addLists.state == .on)
                announce("Settings imported")
            }
        } catch {
            announce("Couldn't import settings: \(error.localizedDescription)")
        }
        return true
    }
}
