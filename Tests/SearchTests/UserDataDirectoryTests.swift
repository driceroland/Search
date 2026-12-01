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

    func testPrepareCreatesMissingNestedRootAndAcceptsExistingDirectory() throws {
        let parent = FileManager.default.temporaryDirectory
            .appendingPathComponent("search-user-data-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        let root = parent.appendingPathComponent("nested/data", isDirectory: true)

        let prepared = try UserDataDirectory.prepare(root)

        XCTAssertTrue(FileManager.default.fileExists(atPath: prepared.path, isDirectory: nil))
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: prepared.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue)
        XCTAssertEqual(try UserDataDirectory.prepare(root).path, prepared.path)
    }

    func testPrepareRejectsExistingRegularFile() throws {
        let parent = FileManager.default.temporaryDirectory
            .appendingPathComponent("search-user-data-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let file = parent.appendingPathComponent("not-a-directory")
        try Data("file".utf8).write(to: file)

        XCTAssertThrowsError(try UserDataDirectory.prepare(file)) { error in
            XCTAssertEqual(error as? UserDataDirectory.ArgumentError, .notDirectory(file.path))
        }
    }

    func testWebKitStoreIdentifiersAreStableAndRootScoped() {
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000123")!
        let first = URL(fileURLWithPath: "/tmp/first")
        let second = URL(fileURLWithPath: "/tmp/second")
        XCTAssertEqual(Store.websiteStoreIdentifier(id, root: nil), id)
        XCTAssertEqual(Store.websiteStoreIdentifier(id, root: first), Store.websiteStoreIdentifier(id, root: first))
        XCTAssertNotEqual(Store.websiteStoreIdentifier(id, root: first), Store.websiteStoreIdentifier(id, root: second))
        XCTAssertEqual(
            Spaces.websiteStoreIdentifier(for: id, root: first),
            Store.websiteStoreIdentifier(id, root: first),
            "Space cleanup must address the same WebKit store that creation uses."
        )
    }

    func testPersonalWebsiteStoreIsDefaultOnlyWithoutCustomRoot() {
        let first = URL(fileURLWithPath: "/tmp/personal-one")
        let second = URL(fileURLWithPath: "/tmp/personal-two")
        XCTAssertNil(Store.personalWebsiteStoreIdentifier(root: nil))
        XCTAssertEqual(
            Store.personalWebsiteStoreIdentifier(root: first),
            Store.personalWebsiteStoreIdentifier(root: first)
        )
        XCTAssertNotEqual(
            Store.personalWebsiteStoreIdentifier(root: first),
            Store.personalWebsiteStoreIdentifier(root: second)
        )
    }

    func testPersistentWebKitIdentifierMappingsShareTheSelectedRoot() {
        let root = URL(fileURLWithPath: "/tmp/search-data-\(UUID().uuidString)")
        let profileID = UUID(uuidString: "00000000-0000-0000-0000-0000000000B2")!
        let spaceID = UUID(uuidString: "00000000-0000-0000-0000-000000000123")!

        // Personal retains WebKit's default store without an override. With
        // an override it gets a distinct deterministic store, as do profiles
        // and spaces, while space cleanup uses that same mapping.
        XCTAssertNil(Store.personalWebsiteStoreIdentifier(root: nil))
        XCTAssertEqual(Store.personalWebsiteStoreIdentifier(root: root),
                       Store.websiteStoreIdentifier(Store.probeStore(1), root: root))
        XCTAssertNotEqual(Store.websiteStoreIdentifier(profileID, root: root), profileID)
        XCTAssertNotEqual(Store.websiteStoreIdentifier(profileID, root: root),
                          Store.websiteStoreIdentifier(profileID, root: URL(fileURLWithPath: root.path + "-other")))
        XCTAssertEqual(Spaces.websiteStoreIdentifier(for: spaceID, root: root),
                       Store.websiteStoreIdentifier(spaceID, root: root))

        // Extensions own a separate configuration ID. Probe IDs are stable
        // across launches and are also root-scoped for named test worlds.
        XCTAssertNotEqual(Store.probeStore(1), Store.probeStore(2))
        XCTAssertNotEqual(Store.websiteStoreIdentifier(Store.probeStore(2), root: root), Store.probeStore(2))
        XCTAssertNotEqual(Store.websiteStoreIdentifier(Store.probeStore(1), root: root),
                          Store.websiteStoreIdentifier(Store.probeStore(2), root: root))
    }

    func testDefaultsKeepStandardSuiteWhenRootIsOmitted() throws {
        let defaults = try XCTUnwrap(Store.userDefaults(forDataRoot: nil))
        XCTAssertTrue(defaults === UserDefaults.standard)
        XCTAssertNil(Store.settingsSuiteName(for: nil))
    }

    func testCustomRootsGetStableIndependentDefaultsSuites() throws {
        let first = URL(fileURLWithPath: "/tmp/search-data-\(UUID().uuidString)/one")
        let second = URL(fileURLWithPath: "/tmp/search-data-\(UUID().uuidString)/two")
        let firstSuite = try XCTUnwrap(Store.settingsSuiteName(for: first))
        XCTAssertEqual(firstSuite, Store.settingsSuiteName(for: first))
        XCTAssertNotEqual(firstSuite, Store.settingsSuiteName(for: second))

        let one = try XCTUnwrap(Store.userDefaults(forDataRoot: first))
        let two = try XCTUnwrap(Store.userDefaults(forDataRoot: second))
        let key = "user-data-directory-test-\(UUID().uuidString)"
        one.set("one", forKey: key)
        defer { one.removeObject(forKey: key) }
        XCTAssertNil(two.object(forKey: key))
    }
}
