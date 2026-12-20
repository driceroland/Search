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

    private struct Header: Decodable {
        let format: String
    }

    /// Only a file that names this format is ours. Other JSON files go
    /// through Bring Things Over's usual spaces and history readers.
    static func read(_ file: URL) throws -> Self? {
        guard file.pathExtension.lowercased() == "json",
              let data = try? ImportRead.data(file, limit: byteLimit) else {
            return nil
        }
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data), header.format == fileFormat else {
            return nil
        }
        let transfer = try decoder.decode(Self.self, from: data)
        guard transfer.version == 1 else {
            throw FileError.version
        }
        return transfer
    }

    func write(to file: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(self)
        guard data.count <= Self.byteLimit else {
            throw FileError.size
        }
        try data.write(to: file, options: .atomic)
    }

    @MainActor
    static func capture(_ prefs: Preferences, filters: CustomFilters) -> Self {
        Self(
            look: prefs.look.rawValue,
            sidebar: prefs.sidebar,
            sidebarPosition: prefs.sidePosition.rawValue,
            sidebarHides: prefs.sideHides,
            roomyTabs: prefs.roomyTabs,
            showsGroupColourBelowTabs: prefs.showsGroupColourBelowTabs,
            compactTabStrip: prefs.compactStrip,
            navigationOnLeft: prefs.navigationLeft,
            showsBookmarksBar: prefs.bookmarksBar,
            newTabPosition: prefs.newTabPlace.rawValue,
            newTabAfterCurrent: prefs.newTabAfterCurrent,
            groupsCommandLinks: prefs.groupsCommandLinks,
            sleepsTabs: prefs.sleepsTabs,
            blocksAdsAndTrackers: prefs.shielded,
            removesClickIDs: prefs.removesClickIDs,
            sendsPrivacySignal: prefs.sendsPrivacySignal,
            usesCustomFilters: filters.enabled,
            customFilters: filters.myFilters,
            filterSubscriptions: filters.lists
        )
    }

    /// The protections on now that the file would turn off, named in the
    /// question before anything is applied: a file from someone else can't
    /// switch them off unseen.
    @MainActor
    func turnsOff(_ prefs: Preferences, filters: CustomFilters) -> [String] {
        var off: [String] = []
        if prefs.shielded, blocksAdsAndTrackers == false {
            off.append("Block ads and trackers")
        }
        if prefs.removesClickIDs, removesClickIDs == false {
            off.append("Remove click trackers from links")
        }
        if prefs.sendsPrivacySignal,
           sendsPrivacySignal == false {
            off.append("Tell sites not to sell or share your data")
        }
        if filters.enabled, usesCustomFilters == false {
            off.append("your custom filters")
        }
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
        if let look = look.flatMap(Look.init(rawValue:)) {
            prefs.look = look
        }
        if let sidebar {
            prefs.sidebar = sidebar
        }
        if let side = sidebarPosition.flatMap(SidebarPosition.init(rawValue:)) {
            prefs.sidePosition = side
        }
        if let sidebarHides {
            prefs.sideHides = sidebarHides
        }
        if let roomyTabs {
            prefs.roomyTabs = roomyTabs
        }
        if let showsGroupColourBelowTabs {
            prefs.showsGroupColourBelowTabs = showsGroupColourBelowTabs
        }
        if let compactTabStrip {
            prefs.compactStrip = compactTabStrip
        }
        if let navigationOnLeft {
            prefs.navigationLeft = navigationOnLeft
        }
        if let showsBookmarksBar {
            prefs.bookmarksBar = showsBookmarksBar
        }
        if let position = newTabPosition.flatMap(NewTabPlace.init(rawValue:)) {
            prefs.newTabPlace = position
        }
        if let newTabAfterCurrent {
            prefs.newTabAfterCurrent = newTabAfterCurrent
        }
        if let groupsCommandLinks {
            prefs.groupsCommandLinks = groupsCommandLinks
        }
        if let sleepsTabs {
            prefs.sleepsTabs = sleepsTabs
        }
        if let blocksAdsAndTrackers {
            prefs.shielded = blocksAdsAndTrackers
        }
        if let removesClickIDs {
            prefs.removesClickIDs = removesClickIDs
        }
        if let sendsPrivacySignal {
            prefs.sendsPrivacySignal = sendsPrivacySignal
        }
        if usesCustomFilters == false {
            filters.setEnabled(false)
        }
        if let customFilters {
            filters.save(customFilters)
        }
        if addSubscriptions {
            filters.add(newSubscriptions(excluding: filters.lists))
        }
        if usesCustomFilters == true {
            filters.setEnabled(true)
        }
    }

    enum FileError: LocalizedError {
        case size, version

        var errorDescription: String? {
            switch self {
            case .size:
                return "The settings file is larger than 1 MB."
            case .version:
                return "This settings file needs a newer version of Search."
            }
        }
    }
}

extension Browser {
    func exportSettings() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Search Settings.json"
        panel.message = "Save your appearance, tabs, privacy and ad blocking settings, including your custom rules and subscription addresses."
        let save: (NSApplication.ModalResponse) -> Void = { [weak self] result in
            guard result == .OK, let file = panel.url, let self else {
                return
            }
            do {
                try SettingsTransfer.capture(self.prefs, filters: .shared).write(to: file)
                self.announce("Settings exported", file: file)
            } catch {
                self.announce("Couldn't save settings: \(error.localizedDescription)")
            }
        }
        if let window {
            panel.beginSheetModal(for: window, completionHandler: save)
        } else {
            save(panel.runModal())
        }
    }

    /// True once the selected file has identified itself as Search settings.
    func takeSettingsFile(_ file: URL) -> Bool {
        do {
            guard let transfer = try SettingsTransfer.read(file) else {
                return false
            }
            let filters = CustomFilters.shared
            let subscriptions = transfer.newSubscriptions(excluding: filters.lists)
            let alert = NSAlert()
            alert.messageText = "Import Search settings?"
            alert.informativeText = "This applies the appearance, tab, privacy and ad blocking choices in the file. Custom rules from the file replace the current custom rules."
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
