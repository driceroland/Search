import XCTest

final class MenuLocalizationTests: XCTestCase {
    func testMenuTranslationsPreserveFormatArguments() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Localization")
        var reference: Set<String>?
        for language in ["ja", "zh-Hans"] {
            let url = root.appendingPathComponent("\(language).lproj/Localizable.strings")
            let strings = try PropertyListDecoder().decode([String: String].self, from: Data(contentsOf: url))
            for key in ["Tabs", "Bookmarks", "History", "New Tab", "Reopen %@", "Pin %lld Tabs"] {
                XCTAssertNotNil(strings[key], "\(language): \(key)")
            }
            if let reference { XCTAssertEqual(Set(strings.keys), reference) }
            reference = Set(strings.keys)
            for (key, value) in strings {
                XCTAssertFalse(value.isEmpty, "\(language): \(key)")
                XCTAssertEqual(arguments(key), arguments(value), "\(language): \(key)")
            }
        }
    }

    private func arguments(_ string: String) -> [String] {
        string.matches(of: #/%(?:lld|@|%)/#).map { String($0.output) }
    }
}
