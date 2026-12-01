import XCTest
@testable import Search

final class UserDataDirectoryTests: XCTestCase {
    func testOmittedOptionLeavesDefaultAlone() throws {
        XCTAssertNil(try UserDataDirectory.parse(["Search"], workingDirectory: URL(fileURLWithPath: "/tmp")))
    }

    func testRelativePathUsesLaunchDirectory() throws {
        let root = try XCTUnwrap(UserDataDirectory.parse(
            ["Search", "--user-data-dir", "browser-data"],
            workingDirectory: URL(fileURLWithPath: "/tmp/launch")
        ))
        XCTAssertEqual(root.path, "/tmp/launch/browser-data")
    }

    func testAbsolutePathIsPreserved() throws {
        let root = try XCTUnwrap(UserDataDirectory.parse(
            ["Search", "--user-data-dir", "/var/tmp/browser-data"],
            workingDirectory: URL(fileURLWithPath: "/tmp/launch")
        ))
        XCTAssertEqual(root.path, "/var/tmp/browser-data")
    }

    func testRejectsMissingEmptyRepeatedAndEqualsArguments() {
        let cwd = URL(fileURLWithPath: "/tmp")
        XCTAssertThrowsError(try UserDataDirectory.parse(["Search", "--user-data-dir"], workingDirectory: cwd))
        XCTAssertThrowsError(try UserDataDirectory.parse(["Search", "--user-data-dir", ""], workingDirectory: cwd))
        XCTAssertThrowsError(try UserDataDirectory.parse(
            ["Search", "--user-data-dir", "one", "--user-data-dir", "two"], workingDirectory: cwd
        ))
        XCTAssertThrowsError(try UserDataDirectory.parse(["Search", "--user-data-dir=/tmp/data"], workingDirectory: cwd))
    }

    func testWebKitStoreIdentifiersAreStableAndRootScoped() {
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000123")!
        let first = URL(fileURLWithPath: "/tmp/first")
        let second = URL(fileURLWithPath: "/tmp/second")
        XCTAssertEqual(Store.websiteStoreIdentifier(id, root: nil), id)
        XCTAssertEqual(Store.websiteStoreIdentifier(id, root: first), Store.websiteStoreIdentifier(id, root: first))
        XCTAssertNotEqual(Store.websiteStoreIdentifier(id, root: first), Store.websiteStoreIdentifier(id, root: second))
    }
}
