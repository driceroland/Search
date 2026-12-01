import XCTest
import Darwin
@testable import Search

final class InstanceDirectoryLockTests: XCTestCase {
    func testSameRootHasOneOwnerUntilItsLeaseEnds() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("Search-instance-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        var first: InstanceDirectoryLock?
        if case .owner(let lease) = try InstanceDirectoryLock.claim(root: root, lockDirectory: root) {
            first = lease
        } else {
            XCTFail("The first process should own a new data root")
            return
        }
        if case .alreadyRunning(let pid) = try InstanceDirectoryLock.claim(root: root, lockDirectory: root) {
            XCTAssertEqual(pid, getpid())
        } else {
            XCTFail("A second process must not recover or write the same root")
        }

        first = nil
        if case .owner = try InstanceDirectoryLock.claim(root: root, lockDirectory: root) {
            // A later launch can own the root after the previous process exits.
        } else {
            XCTFail("The lock should be released with its owner's lease")
        }
    }

    func testDifferentRootsCanBeOwnedAtTheSameTime() throws {
        let parent = FileManager.default.temporaryDirectory
            .appendingPathComponent("Search-roots-\(UUID().uuidString)", isDirectory: true)
        let firstRoot = parent.appendingPathComponent("one", isDirectory: true)
        let secondRoot = parent.appendingPathComponent("two", isDirectory: true)
        try FileManager.default.createDirectory(at: firstRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: secondRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: parent) }

        guard case .owner(let first) = try InstanceDirectoryLock.claim(root: firstRoot, lockDirectory: firstRoot),
              case .owner(let second) = try InstanceDirectoryLock.claim(root: secondRoot, lockDirectory: secondRoot) else {
            return XCTFail("Different roots should not contend")
        }
        withExtendedLifetime((first, second)) {}
    }

    func testUnlockedLockWithStalePIDCanBeClaimed() throws {
        try assertUnlockedLockContentsCanBeClaimed("99999999\n")
    }

    func testUnlockedLockWithEmptyPIDCanBeClaimed() throws {
        try assertUnlockedLockContentsCanBeClaimed("")
    }

    private func assertUnlockedLockContentsCanBeClaimed(_ contents: String) throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("Search-instance-recovery-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        var initial: InstanceDirectoryLock?
        guard case .owner(let lease) = try InstanceDirectoryLock.claim(root: root, lockDirectory: root) else {
            return XCTFail("A new root should be claimable")
        }
        initial = lease
        initial = nil

        let lockFile = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .first { $0.lastPathComponent.hasSuffix(".lock") })
        try Data(contents.utf8).write(to: lockFile)

        guard case .owner(let recovered) = try InstanceDirectoryLock.claim(root: root, lockDirectory: root) else {
            return XCTFail("An unlocked lock file should be claimable despite stale or empty PID text")
        }
        withExtendedLifetime(recovered) {}
    }
}
