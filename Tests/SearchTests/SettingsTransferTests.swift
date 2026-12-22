import Foundation
import XCTest
@testable import Search

final class SettingsTransferTests: XCTestCase {
    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("settings-transfer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        return folder
    }

    func testSettingsFileRoundTrip() throws {
        let file = try makeFolder().appendingPathComponent("Search Settings.json")
        let sent = SettingsTransfer(look: "dark", sidebar: false, showsGroupColourBelowTabs: true, newTabPosition: "next",
                                    groupsCommandLinks: true, blocksAdsAndTrackers: true, usesCustomFilters: true,
                                    customFilters: "example.com##.ad",
                                    filterSubscriptions: ["https://example.com/filter.txt"])
        try sent.write(to: file)
        XCTAssertEqual(try SettingsTransfer.read(file), sent)
    }

    func testOtherJSONAndLinksAreNotSettingsFiles() throws {
        let folder = try makeFolder()
        let original = folder.appendingPathComponent("settings.json")
        try SettingsTransfer().write(to: original)
        let link = folder.appendingPathComponent("link.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: original)
        XCTAssertNil(try SettingsTransfer.read(link))

        try Data(#"{"metadata":{"data_type":"history"},"history":[]}"#.utf8).write(to: original)
        XCTAssertNil(try SettingsTransfer.read(original))
    }

    func testFutureOrOversizedFileIsRejected() throws {
        let file = try makeFolder().appendingPathComponent("settings.json")
        try SettingsTransfer(version: 2).write(to: file)
        XCTAssertThrowsError(try SettingsTransfer.read(file))

        let tooLong = String(repeating: " ", count: SettingsTransfer.byteLimit)
        XCTAssertThrowsError(try SettingsTransfer(customFilters: tooLong).write(to: file))
        try Data(repeating: 32, count: SettingsTransfer.byteLimit + 1).write(to: file)
        XCTAssertNil(try SettingsTransfer.read(file))
    }

    func testOtherDefaultsAreIgnored() throws {
        let file = try makeFolder().appendingPathComponent("settings.json")
        let json = """
        {
          "format": "search-settings",
          "version": 1,
          "look": "dark",
          "bench": true,
          "downloads.ask": false,
          "search.custom": "https://example.com/?q=%s"
        }
        """
        try Data(json.utf8).write(to: file)
        XCTAssertEqual(try SettingsTransfer.read(file), SettingsTransfer(look: "dark"))
    }

    @MainActor
    func testSubscriptionsAreValidatedAndDeduplicatedBeforeImport() throws {
        TestWorld.enter()
        let filters = try makeTransferFilters()
        filters.add(URL(string: "https://lists.example/current.txt")!)
        let transfer = SettingsTransfer(filterSubscriptions: [
            "https://lists.example:443/current.txt",
            "https://LISTS.example/new.txt#fragment",
            "https://lists.example/new.txt",
            "https://user:secret@lists.example/private.txt",
            "http://lists.example/insecure.txt"
        ])
        let plan = try SettingsPlan(SettingsCatalog.convert(transfer), prefs: Preferences(), filters: filters, shortcuts: ShortcutStore())
        XCTAssertEqual(plan.rows.map(\.detail), ["https://lists.example/new.txt"])
        XCTAssertTrue(plan.defaults.isEmpty)
    }
}

/// A file that switches protections off says so before it is applied.
@MainActor
final class SettingsTransferTurnsOffTests: XCTestCase {
    func testProtectionsTheFileTurnsOffAreNamed() throws {
        TestWorld.enter()
        // Read against what is on in this test world, changing nothing.
        let prefs = Preferences()
        var expected: [String] = []
        if prefs.shielded { expected.append("Block ads and trackers") }
        if prefs.sendsPrivacySignal { expected.append("Tell sites not to sell or share your data") }
        func warnings(_ file: SettingsTransfer) throws -> [String] {
            let plan = try SettingsPlan(SettingsCatalog.convert(file), prefs: prefs, filters: .shared, shortcuts: .shared)
            return plan.rows.filter { $0.warning != nil }.map(\.title)
        }
        XCTAssertEqual(try warnings(SettingsTransfer(blocksAdsAndTrackers: false, sendsPrivacySignal: false)), expected)
        XCTAssertEqual(try warnings(SettingsTransfer(blocksAdsAndTrackers: true, sendsPrivacySignal: true)), [])
        XCTAssertEqual(try warnings(SettingsTransfer()), [])
    }
}

private extension SettingsTransfer {
    func write(to file: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(self)
        guard data.count <= Self.byteLimit else { throw FileError.size }
        try data.write(to: file, options: .atomic)
    }
}
