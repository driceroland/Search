import CoreServices
import XCTest
@testable import Search

final class MarkDownloadedTests: XCTestCase {
    private func file(_ name: String) throws -> (URL, () -> Void) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("mark-downloaded-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(name)
        try Data("%PDF-1.4".utf8).write(to: file)
        return (file, { try? FileManager.default.removeItem(at: folder) })
    }

    private func properties(_ file: URL) throws -> [String: Any] {
        try XCTUnwrap(try file.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties)
    }

    /// Get Info's Where from, as Finder reads it.
    private func whereFrom(_ file: URL) -> [String]? {
        let name = "com.apple.metadata:kMDItemWhereFroms"
        let size = getxattr(file.path, name, nil, 0, 0, 0)
        guard size > 0 else {
            return nil
        }
        var data = Data(count: size)
        _ = data.withUnsafeMutableBytes { getxattr(file.path, name, $0.baseAddress, size, 0, 0) }
        return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String]
    }

    func testASavedFileIsMarkedAsDownloaded() throws {
        let (file, done) = try file("a.pdf")
        defer { done() }

        Browser.markDownloaded(file)

        let properties = try properties(file)
        XCTAssertEqual(properties[kLSQuarantineTypeKey as String] as? String, kLSQuarantineTypeWebDownload as String)
        XCTAssertEqual(properties[kLSQuarantineAgentNameKey as String] as? String, "Search")
        XCTAssertNil(whereFrom(file), "no address was given, so none goes with it")
    }

    /// A download as WebKit leaves it: marked, with no app's name and as a
    /// sandboxed app's file, so macOS said "created by the app (null)"
    /// (#1731). Its mark is kept, its time too, and it says Search and a web
    /// download; the address it came from is its Where from.
    func testWebKitsMarkGetsSearchsNameAndTheAddress() throws {
        let (file, done) = try file("a.dmg")
        defer { done() }
        let webkits = "0083;6b0c0c2e;;"
        XCTAssertEqual(setxattr(file.path, "com.apple.quarantine", webkits, webkits.utf8.count, 0, 0), 0)
        let before = try properties(file)
        XCTAssertNil(before[kLSQuarantineAgentNameKey as String], "WebKit's mark names no app")
        XCTAssertEqual(before[kLSQuarantineTypeKey as String] as? String, "LSQuarantineTypeSandboxed")

        Browser.markDownloaded(file, from: URL(string: "https://someone:secret@example.com/files/a.dmg?v=2"))

        let after = try properties(file)
        XCTAssertEqual(after[kLSQuarantineAgentNameKey as String] as? String, "Search")
        XCTAssertEqual(after[kLSQuarantineTypeKey as String] as? String, kLSQuarantineTypeWebDownload as String)
        XCTAssertEqual(
            after[kLSQuarantineTimeStampKey as String] as? Date,
            before[kLSQuarantineTimeStampKey as String] as? Date,
            "still the time WebKit marked it"
        )
        XCTAssertEqual(whereFrom(file), ["https://example.com/files/a.dmg?v=2"], "the address, without its password")
    }

    /// An address another app can't fetch says nothing: a blob: or data: one.
    func testAPagesOwnAddressIsNoWhereFrom() throws {
        let (file, done) = try file("b.txt")
        defer { done() }

        Browser.markDownloaded(file, from: URL(string: "blob:https://example.com/8c1f2a"))
        Browser.markDownloaded(file, from: URL(string: "data:text/plain,hello"))

        XCTAssertEqual(try properties(file)[kLSQuarantineAgentNameKey as String] as? String, "Search")
        XCTAssertNil(whereFrom(file))
    }
}
