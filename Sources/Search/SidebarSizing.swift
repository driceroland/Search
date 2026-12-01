import Foundation

enum SidebarMeasure: String, CaseIterable, Identifiable {
    case width, inset, topBar, lightsLeft, lightsTop, navigationButton, addressHeight, addressText, addressButton
    case tabHeight, tabText, tabIcon, pinnedTabIcon, tabSpacing, pinHeight, pinIcon, pinSpacing

    static let settingsKey = "sidebar.sizes"
    /// The switch that makes the sizes count (experimental).
    static let onKey = "sidebar.sizing.on"
    static let idPrefix = "sidebar.size."
    var id: String { Self.idPrefix + rawValue }

    init?(settingsID: String) {
        guard settingsID.hasPrefix(Self.idPrefix) else { return nil }
        self.init(rawValue: String(settingsID.dropFirst(Self.idPrefix.count)))
    }
    var key: String { self == .width ? "sidebar.width" : Self.settingsKey }

    var title: String {
        switch self {
        case .width: return "Sidebar width"
        case .inset: return "Side margins"
        case .topBar: return "Top bar height"
        case .lightsLeft: return "Traffic lights from the left"
        case .lightsTop: return "Traffic lights from the top"
        case .navigationButton: return "Navigation button width"
        case .addressHeight: return "Address bar height"
        case .addressText: return "Address text size"
        case .addressButton: return "Address button width"
        case .tabHeight: return "Tab row height"
        case .tabText: return "Tab title size"
        case .tabIcon: return "Tab icon size"
        case .pinnedTabIcon: return "Pinned tab icon size"
        case .tabSpacing: return "Space between tabs"
        case .pinHeight: return "Pinned tile height"
        case .pinIcon: return "Essentials icon size"
        case .pinSpacing: return "Space between pinned tiles"
        }
    }

    var range: ClosedRange<CGFloat> {
        switch self {
        case .width: return Metrics.sideMin...Metrics.sideMax
        case .inset: return 4...24
        case .topBar: return 32...72
        // The close button's centre, from the column's top-left corner.
        case .lightsLeft: return 8...60
        case .lightsTop: return 8...40
        case .navigationButton: return 18...36
        case .addressHeight, .tabHeight: return 24...64
        case .addressText, .tabText: return 10...20
        case .addressButton: return 16...36
        case .tabIcon, .pinnedTabIcon: return 12...22
        case .pinIcon: return 8...36
        case .tabSpacing, .pinSpacing: return 0...16
        case .pinHeight: return 24...72
        }
    }

    static func read(_ store: UserDefaults) -> [String: Double] {
        let stored = store.dictionary(forKey: settingsKey) ?? [:]
        return allCases.reduce(into: [:]) { sizes, measure in
            guard measure != .width, let value = stored[measure.rawValue] as? Double,
                  measure.range.contains(CGFloat(value)) else { return }
            sizes[measure.rawValue] = value
        }
    }
}
