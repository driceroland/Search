import Foundation
import XCTest
@testable import Search

/// A write killed before its rename leaves `.<name>.<turn>.writing` beside
/// the file, with the same rows: Clear History takes it with the rest
///, but not one a write of this run may still be filling.
@MainActor
final class BackupsWipeStrayTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let files = FileManager.default

    private func stray(_ name: String, age: TimeInterval) throws -> URL {
        let url = Store.folder.appendingPathComponent(name)
        try files.createDirectory(at: Store.folder, withIntermediateDirectories: true)
        try Data(#"{"tabs":["#.utf8).write(to: url)
        try files.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: url.path)
        return url
    }

    func testClearHistoryTakesAStrayLeftByACrash() throws {
        let old = try stray(".session-\(UUID().uuidString).json.4711.writing", age: 3600)
        let fresh = try stray(".history.json.12.writing", age: 0)
        defer { try? files.removeItem(at: fresh) }
        Backups.wipe()
        XCTAssertFalse(files.fileExists(atPath: old.path), "a crash's stray survives Clear History")
        XCTAssertTrue(files.fileExists(atPath: fresh.path), "a write in progress lost its file")
    }
}
