import AppKit
import CryptoKit
import Darwin
import Foundation

/// A held advisory lock makes one process the only writer for a data root.
/// The lock is acquired before Store moves old files or reads recovery copies.
final class InstanceDirectoryLock {
    enum Claim {
        case owner(InstanceDirectoryLock)
        case alreadyRunning(pid_t?)
    }

    private let descriptor: Int32

    private init(descriptor: Int32) {
        self.descriptor = descriptor
    }

    deinit { close(descriptor) }

    static func claim(root: URL, lockDirectory: URL) throws -> Claim {
        try FileManager.default.createDirectory(at: lockDirectory, withIntermediateDirectories: true)
        let canonicalRoot = root.standardizedFileURL.resolvingSymlinksInPath().path
        let digest = SHA256.hash(data: Data(canonicalRoot.utf8))
            .map { String(format: "%02x", $0) }.joined()
        let file = lockDirectory.appendingPathComponent("search-instance-\(digest).lock")
        let descriptor = open(file.path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, mode_t(0o600))
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        if flock(descriptor, LOCK_EX | LOCK_NB) == 0 {
            return try owner(descriptor)
        }
        let code = errno
        if code == EWOULDBLOCK || code == EAGAIN {
            if let pid = ownerPID(descriptor) {
                close(descriptor)
                return .alreadyRunning(pid)
            }
            // If the previous owner died before it wrote its PID, its lock
            // is gone now. Take it here instead of making the user retry.
            if flock(descriptor, LOCK_EX | LOCK_NB) == 0 { return try owner(descriptor) }
            let retryCode = errno
            close(descriptor)
            if retryCode == EWOULDBLOCK || retryCode == EAGAIN { return .alreadyRunning(nil) }
            throw POSIXError(POSIXErrorCode(rawValue: retryCode) ?? .EIO)
        }
        close(descriptor)
        throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }

    private static func owner(_ descriptor: Int32) throws -> Claim {
        let process = "\(getpid())\n"
        guard ftruncate(descriptor, 0) == 0,
              lseek(descriptor, 0, SEEK_SET) >= 0,
              process.withCString({ write(descriptor, $0, process.utf8.count) }) == process.utf8.count else {
            let code = errno
            close(descriptor)
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        return .owner(InstanceDirectoryLock(descriptor: descriptor))
    }

    private static func ownerPID(_ descriptor: Int32) -> pid_t? {
        // The lock holder writes this immediately after taking the lock. A
        // second launch can arrive before that write is visible, so wait long
        // enough for a slow filesystem without taking over a held lock.
        for _ in 0..<200 {
            var bytes = [UInt8](repeating: 0, count: 32)
            let count = pread(descriptor, &bytes, bytes.count, 0)
            if count > 0 {
                let text = String(decoding: bytes[..<count], as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if let pid = pid_t(text), pid > 0 { return pid }
            }
            usleep(10_000)
        }
        return nil
    }
}

/// Claims this process's data root once, before startup recovery or writes.
enum InstanceCoordinator {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var lease: InstanceDirectoryLock?
    nonisolated(unsafe) private static var started = false

    static func start(root: URL, lockDirectory: URL) {
        guard !Store.testing else { return }
        lock.lock()
        guard !started else { lock.unlock(); return }
        started = true
        lock.unlock()

        do {
            switch try InstanceDirectoryLock.claim(root: root, lockDirectory: lockDirectory) {
            case .owner(let held):
                lease = held
            case .alreadyRunning(let pid):
                if let pid, let running = NSRunningApplication(processIdentifier: pid) {
                    _ = running.activate(options: [.activateAllWindows])
                } else {
                    fputs("Search: another instance owns this data directory, but its process ID is unavailable. Exiting without opening it.\n", stderr)
                }
                exit(EXIT_SUCCESS)
            }
        } catch {
            fputs("Search: couldn't coordinate this data directory: \(error)\n", stderr)
            exit(EXIT_FAILURE)
        }
    }
}
