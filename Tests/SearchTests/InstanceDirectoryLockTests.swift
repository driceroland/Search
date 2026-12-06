import XCTest
import Darwin
@testable import Search

final class InstanceDirectoryLockTests: XCTestCase {
    func testCustomDataFolderSelectionClaimsTheRootBeforeReturning() throws {
        let parent = FileManager.default.temporaryDirectory
            .appendingPathComponent("Search-custom-instance-\(UUID().uuidString)", isDirectory: true)
        let root = parent.appendingPathComponent("Search", isDirectory: true)
        let support = parent.appendingPathComponent("Application Support", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: parent) }

        var leases: [InstanceDirectoryLock] = []
        var joinedPID: pid_t?
        let coordinate: (URL, URL) -> Void = { dataRoot, lockDirectory in
            XCTAssertEqual(dataRoot, root)
            XCTAssertEqual(lockDirectory, support)
            do {
                switch try InstanceDirectoryLock.claim(root: dataRoot, lockDirectory: lockDirectory) {
                case .owner(let lease): leases.append(lease)
                case .alreadyRunning(let pid): joinedPID = pid
                }
            } catch {
                XCTFail("The selected custom data root should be claimable: \(error)")
            }
        }

        let first = Store.coordinatedFolder(
            userDataDirectory: nil,
            defaultFolder: root,
            defaultLockDirectory: support,
            testing: false,
            coordinate: coordinate
        )
        let second = Store.coordinatedFolder(
            userDataDirectory: root,
            defaultFolder: root.appendingPathComponent("default"),
            defaultLockDirectory: support,
            testing: false,
            coordinate: coordinate
        )

        XCTAssertEqual(first, root)
        XCTAssertEqual(second, root)
        XCTAssertEqual(leases.count, 1, "only one launch may own a custom data root")
        XCTAssertEqual(joinedPID, getpid(), "a repeated launch joins the process that owns the custom root")
    }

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

    func testContendedLockWaitsForOwnerPIDToBecomeReadable() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("Search-instance-delayed-pid-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        guard case .owner(let lease) = try InstanceDirectoryLock.claim(root: root, lockDirectory: root) else {
            return XCTFail("A new root should be claimable")
        }
        let lockFile = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .first { $0.lastPathComponent.hasSuffix(".lock") })
        let descriptor = open(lockFile.path, O_RDWR)
        XCTAssertGreaterThanOrEqual(descriptor, 0)
        defer { close(descriptor) }
        XCTAssertEqual(ftruncate(descriptor, 0), 0)

        let written = DispatchSemaphore(value: 0)
        DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(300)) {
            let process = "\(getpid())\n"
            _ = process.withCString { pwrite(descriptor, $0, process.utf8.count, 0) }
            written.signal()
        }

        guard case .alreadyRunning(let pid) = try InstanceDirectoryLock.claim(root: root, lockDirectory: root) else {
            return XCTFail("A held lock must remain owned while its PID becomes readable")
        }
        XCTAssertEqual(written.wait(timeout: .now() + 1), .success)
        XCTAssertEqual(pid, getpid())
        withExtendedLifetime(lease) {}
    }

    func testDifferentRootsCanBeOwnedAtTheSameTime() throws {
        let parent = FileManager.default.temporaryDirectory
            .appendingPathComponent("Search-roots-\(UUID().uuidString)", isDirectory: true)
        let firstRoot = parent.appendingPathComponent("one", isDirectory: true)
        let secondRoot = parent.appendingPathComponent("two", isDirectory: true)
        let sharedLockDirectory = parent.appendingPathComponent("Application Support", isDirectory: true)
        try FileManager.default.createDirectory(at: firstRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: secondRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: parent) }

        guard case .owner(let first) = try InstanceDirectoryLock.claim(root: firstRoot, lockDirectory: sharedLockDirectory),
              case .owner(let second) = try InstanceDirectoryLock.claim(root: secondRoot, lockDirectory: sharedLockDirectory) else {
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
        if case .owner(let lease) = try InstanceDirectoryLock.claim(root: root, lockDirectory: root) {
            initial = lease
        } else {
            return XCTFail("A new root should be claimable")
        }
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
