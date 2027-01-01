import XCTest

final class MenuLocalizationTests: XCTestCase {
    func testMenuTranslationsPreserveFormatArguments() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Localization")
        let folders = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "lproj" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        XCTAssertFalse(folders.isEmpty)
        var reference: Set<String>?
        for folder in folders {
            let language = folder.lastPathComponent
            let url = folder.appendingPathComponent("Localizable.strings")
            let strings = try PropertyListDecoder().decode([String: String].self, from: Data(contentsOf: url))
            for key in ["Tabs", "Bookmarks", "History", "New Tab", "Reopen %@", "Pin %lld Tabs"] {
                XCTAssertNotNil(strings[key], "\(language): \(key)")
            }
            if let reference {
                XCTAssertEqual(Set(strings.keys), reference, language)
            } else {
                reference = Set(strings.keys)
            }
            for (key, value) in strings {
                XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(language): \(key)")
                XCTAssertEqual(arguments(key), arguments(value), "\(language): \(key)")
            }
        }
    }

    private func arguments(_ string: String) -> [String] {
        string.matches(of: #/%(?:lld|@|%)?/#).map { String($0.output) }
    }
}
