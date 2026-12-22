import Foundation

/// Read-only compatibility with the original JSON settings format.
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
              let data = try? ImportRead.data(file, limit: byteLimit) else { return nil }
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data), header.format == fileFormat else { return nil }
        let transfer = try decoder.decode(Self.self, from: data)
        guard transfer.version == 1 else { throw FileError.version }
        return transfer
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
