import XCTest
@testable import Search

/// Settings › Shortcuts' search finds a command by its menu too (#2134).
@MainActor
final class ShortcutHuntTests: XCTestCase {
    private func command(_ id: String) throws -> Command {
        try XCTUnwrap(Command.all.first { $0.id == id })
    }

    func testBookmarkFindsSaveToBookmarks() throws {
        let add = try command("bookmarks.add")
        XCTAssertTrue(add.found(by: "bookm", key: add.defaultKey))
        XCTAssertTrue(add.found(by: "Bookmark", key: add.defaultKey))
    }

    func testNameAndKeyStillFind() throws {
        let add = try command("bookmarks.add")
        XCTAssertTrue(add.found(by: "save to", key: add.defaultKey))
        XCTAssertTrue(add.found(by: "⇧⌘B", key: add.defaultKey))
        XCTAssertTrue(add.found(by: "", key: nil))
        XCTAssertFalse(add.found(by: "reload", key: add.defaultKey))
    }
}
