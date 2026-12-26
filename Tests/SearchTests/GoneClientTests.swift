import Darwin
import XCTest
@testable import Search

/// A client that hangs up before Search gets to it: writing to it fails,
/// rather than ending the app with SIGPIPE.
final class GoneClientTests: XCTestCase {
    private var folder: URL!
    private var socket: URL { folder.appendingPathComponent("a.sock") }

    override func setUp() {
        // Short: a Unix socket's path has 104 bytes at most.
        folder = URL(fileURLWithPath: "/tmp/search-gone-\(getpid())", isDirectory: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    /// Asked before anything is written: a socket that isn't would end the
    /// test run.
    private func quiet(_ fd: Int32) -> Bool {
        var on = Int32(0)
        var size = socklen_t(MemoryLayout<Int32>.size)
        return getsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, &size) == 0 && on != 0
    }

    private func checkAWriteOnlyFails(_ fd: Int32, line: UInt = #line) {
        guard quiet(fd) else { return XCTFail("a write to it would end the app", line: line) }
        XCTAssertEqual(write(fd, "y", 1), -1, line: line)
        XCTAssertEqual(errno, EPIPE, line: line)
    }

    /// Gone before it was accepted, with words sent or none, and after.
    func testAConnectionAlreadyHungUpIsQuiet() throws {
        let listener = try XCTUnwrap(AgentControl.listen(folder: folder, socket: socket))
        defer { close(listener) }
        for words in ["x\n", ""] {
            let client = try XCTUnwrap(UnixSocket.connect(socket))
            if !words.isEmpty { XCTAssertEqual(write(client, words, words.utf8.count), words.utf8.count) }
            close(client)
            let fd = accept(listener, nil, nil)
            XCTAssertGreaterThanOrEqual(fd, 0)
            defer { close(fd) }
            checkAWriteOnlyFails(fd)
        }
        let client = try XCTUnwrap(UnixSocket.connect(socket))
        let fd = accept(listener, nil, nil)
        defer { close(fd) }
        XCTAssertTrue(UnixSocket.sameUser(fd))
        close(client)
        checkAWriteOnlyFails(fd)
    }

    /// Why it is asked of the listener: too late on a connection gone.
    func testMacOSRefusesItOnceTheOtherEndHasGone() throws {
        var pair: [Int32] = [-1, -1]
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair), 0)
        defer { close(pair[0]) }
        close(pair[1])
        AgentControl.keepQuiet(pair[0])
        XCTAssertFalse(quiet(pair[0]))
    }

    /// Search's own end: a keeper that refuses it, hanging up at once.
    @available(macOS 15.4, *)
    func testAKeeperThatHangsUpAtOnceDoesNotEndSearch() throws {
        let listener = try XCTUnwrap(AgentControl.listen(folder: folder, socket: socket))
        defer { close(listener) }
        let ours = try XCTUnwrap(UnixSocket.connect(socket))
        close(accept(listener, nil, nil))
        let channel = KeeperChannel(fd: ours)
        defer { channel.close() }
        guard quiet(ours) else { return XCTFail("a message to it would end the app") }
        XCTAssertFalse(channel.send(["hello": 1]))
    }

    /// The folder and the socket stay this user's alone.
    func testTheSocketIsStillThisUsersAlone() throws {
        let listener = try XCTUnwrap(AgentControl.listen(folder: folder, socket: socket))
        defer { close(listener) }
        var info = stat()
        XCTAssertEqual(lstat(folder.path, &info), 0)
        XCTAssertEqual(info.st_mode & 0o777, 0o700)
        XCTAssertEqual(lstat(socket.path, &info), 0)
        XCTAssertEqual(info.st_mode & 0o777, 0o600)
        XCTAssertEqual(info.st_uid, getuid())
    }
}
