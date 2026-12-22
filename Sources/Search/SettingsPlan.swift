import Foundation

/// Snapshot the proposed effects, including anything a setter would change
/// indirectly. Reading a file and canceling the review never call a setter.
@MainActor
struct SettingsPlan {
    typealias Entry = SettingsDocument.Entry
    typealias Value = SettingsDocument.Value

    struct Row: Identifiable, Equatable {
        let entry: Entry
        let title: String
        let detail: String
        let warning: String?
        var id: String { entry.id }
    }

    let rows: [Row]
    let skipped: Int
    private let source: [Entry]
    private let prefs: Preferences
    private let filters: CustomFilters
    private let shortcuts: ShortcutStore
    private let existingLists: [String]
    private let existingRules: String
    private let existingEnabled: Bool

    var defaults: Set<String> { Set(rows.filter { $0.warning == nil }.map(\.id)) }

    /// Only local navigation and view commands. Never import arbitrary
    /// command identifiers, extension bindings or Stop Agent.
    static let commands: Set<String> = [
        "edit.find", "edit.findNext", "edit.findPrevious", "file.openAddress", "file.newTab",
        "view.sidebar", "view.fold", "view.foldGroups", "view.unfoldGroups", "view.reader",
        "view.zoomIn", "view.zoomOut", "view.actualSize", "tabs.next", "tabs.previous",
        "tabs.search", "tabs.focusLeftPane", "tabs.focusRightPane", "tabs.focusOtherPane"
    ]

    static func capture(_ prefs: Preferences, filters: CustomFilters, shortcuts: ShortcutStore) -> [Entry] {
        var entries = SettingsCatalog.fields.map { Entry($0.id, $0.read(prefs)) }
        entries.append(Entry("shield.custom", .toggle(filters.enabled)))
        if !filters.myFilters.isEmpty { entries.append(Entry("shield.myFilters", .rules(filters.myFilters))) }
        if !filters.lists.isEmpty { entries.append(Entry("shield.lists", .subscriptions(filters.lists))) }
        for id in commands.sorted() where shortcuts.isChanged(id) {
            entries.append(Entry("shortcut." + id, .shortcut(shortcuts.key(for: id))))
        }
        return entries
    }

    /// Used for both export preview and import. All labels come from Search.
    init(_ entries: [Entry], prefs: Preferences, filters: CustomFilters, shortcuts: ShortcutStore,
         exporting: Bool = false) throws {
        self.prefs = prefs
        self.filters = filters
        self.shortcuts = shortcuts
        self.source = entries
        self.existingLists = filters.lists
        self.existingRules = filters.myFilters
        self.existingEnabled = filters.enabled
        var proposed: [String: Value] = [:]
        for entry in entries {
            guard proposed.updateValue(entry.value, forKey: entry.id) == nil else {
                throw SettingsDocument.Failure.malformed
            }
        }
        var rows: [Row] = []
        var skipped = 0
        let folder = Store.settings.string(forKey: Sync.folderKey)?.isEmpty == false
        let cloud = Store.settings.bool(forKey: ICloudSync.onKey)
        for field in SettingsCatalog.fields {
            guard let value = proposed.removeValue(forKey: field.id) else { continue }
            guard field.accepts(value) else { skipped += 1; continue }
            let current = field.read(prefs)
            guard exporting || current != value else { continue }
            var warnings: [String] = []
            if !exporting && field.protection && value == .toggle(false) { warnings.append("Turns protection off.") }
            if !exporting && ((cloud && field.id == "look") || (folder && SyncSettings.known.contains(field.id))) {
                warnings.append("May sync to your other devices.")
            }
            rows.append(Row(entry: Entry(field.id, value), title: field.title,
                            detail: Self.change(current, value, exporting: exporting),
                            warning: warnings.isEmpty ? nil : warnings.joined(separator: " ")))
        }

        if case .toggle(let enabled) = proposed["shield.custom"] {
            proposed.removeValue(forKey: "shield.custom")
            if exporting || enabled != filters.enabled {
                let warning = enabled ? "Can download rules from existing subscriptions." : "Turns custom filters off."
                rows.append(Row(entry: Entry("shield.custom", .toggle(enabled)), title: "Use custom filters",
                                detail: Self.change(.toggle(filters.enabled), .toggle(enabled), exporting: exporting),
                                warning: exporting ? "Include the custom filter switch." : warning))
            }
        }
        if case .rules(let text) = proposed["shield.myFilters"] {
            proposed.removeValue(forKey: "shield.myFilters")
            if exporting || text != filters.myFilters {
                rows.append(Row(entry: Entry("shield.myFilters", .rules(text)), title: "Custom rules",
                                detail: text.isEmpty ? "Empty rule list" : text,
                                warning: exporting ? "May reveal the sites you use." : "Replaces your current custom rules."))
            }
        }
        if case .subscriptions(let lists) = proposed["shield.lists"] {
            proposed.removeValue(forKey: "shield.lists")
            guard lists.count <= 256 else { throw SettingsDocument.Failure.malformed }
            var seen = Set((exporting ? [] : filters.lists).compactMap(CustomFilters.subscriptionURL))
            let valid = lists.compactMap { line -> String? in
                guard line.utf8.count <= 4096, let url = CustomFilters.subscriptionURL(line) else {
                    skipped += 1
                    return nil
                }
                return seen.insert(url).inserted ? url.absoluteString : nil
            }
            if !valid.isEmpty {
                rows.append(Row(entry: Entry("shield.lists", .subscriptions(valid)), title: "Filter subscriptions",
                                detail: valid.joined(separator: "\n"),
                                warning: exporting ? "Addresses may contain private tokens." : "Adds providers. Search downloads rules when filtering is on."))
            }
        }

        var bindings = Set<KeyCombo>()
        for command in Command.all where Self.commands.contains(command.id) {
            let id = "shortcut." + command.id
            guard case .shortcut(let combo) = proposed[id] else { continue }
            proposed.removeValue(forKey: id)
            let current = shortcuts.key(for: command.id)
            var warning = "Custom shortcut."
            if let combo {
                guard Self.allowed(combo) else { skipped += 1; continue }
                guard bindings.insert(combo).inserted else { throw SettingsDocument.Failure.malformed }
                if !exporting, let other = shortcuts.owner(of: combo, except: command.id) {
                    guard Self.commands.contains(other.id) else { skipped += 1; continue }
                    warning = "Releases \(combo.display) from \(other.title)."
                }
            }
            if exporting || current != combo {
                rows.append(Row(entry: Entry(id, .shortcut(combo)), title: command.title,
                                detail: Self.change(.shortcut(current), .shortcut(combo), exporting: exporting),
                                warning: warning))
            }
        }
        self.rows = rows
        self.skipped = skipped + proposed.count
        self.exporting = exporting
    }

    private let exporting: Bool

    private static func allowed(_ combo: KeyCombo) -> Bool {
        let key = combo.key
        let named = ["left", "right", "up", "down", "return", "delete", "space", "tab"] +
            (1...12).map { "f\($0)" }
        let printable = key.utf8.count == 1 && key.utf8.allSatisfy { (33...126).contains($0) }
        return (printable || named.contains(key)) && combo.isUsable && !KeyCombo.isReserved(combo)
            && combo == KeyCombo(key, command: combo.command, shift: combo.shift, option: combo.option, control: combo.control)
    }

    private static func change(_ from: Value, _ to: Value, exporting: Bool) -> String {
        func label(_ value: Value) -> String {
            switch value {
            case .toggle(let on): return on ? "On" : "Off"
            case .number(let n): return String(n)
            case .option(let raw): return raw
            case .shortcut(let key): return key?.display ?? "None"
            default: return ""
            }
        }
        return exporting ? label(to) : "\(label(from)) → \(label(to))"
    }

    func selected(_ ids: Set<String>) -> [Entry] {
        rows.filter { ids.contains($0.id) }.map(\.entry)
    }

    /// A modal panel still runs the main loop. A sync or a second window
    /// could have changed a setting or the owner of a shortcut meanwhile.
    func apply(_ ids: Set<String>) throws {
        guard !exporting else { throw SettingsDocument.Failure.malformed }
        let fresh = try Self(source, prefs: prefs, filters: filters, shortcuts: shortcuts)
        guard fresh.rows == rows, existingLists == filters.lists,
              existingEnabled == filters.enabled, existingRules == filters.myFilters else {
            throw SettingsDocument.Failure.changed
        }
        let changes = Dictionary(uniqueKeysWithValues: selected(ids).map { ($0.id, $0.value) })
        for field in SettingsCatalog.fields {
            if let value = changes[field.id] { field.write(prefs, value) }
        }
        for command in Self.commands.sorted() {
            guard case .shortcut(let key) = changes["shortcut." + command] else { continue }
            if let key { shortcuts.assign(key, to: command) } else { shortcuts.clear(command) }
        }
        if changes["shield.custom"] == .toggle(false) { filters.setEnabled(false) }
        if case .rules(let text) = changes["shield.myFilters"] { filters.save(text) }
        if case .subscriptions(let lists) = changes["shield.lists"] {
            filters.add(lists.compactMap(CustomFilters.subscriptionURL))
        }
        if changes["shield.custom"] == .toggle(true) { filters.setEnabled(true) }
    }
}
