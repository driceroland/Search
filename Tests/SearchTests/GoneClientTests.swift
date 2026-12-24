import Darwin
import XCTest
@testable import Search

/// A client that hangs up before Search gets to it: writing to it fails,
/// rather than ending the app with SIGPIPE.
final class GoneClientTests: XCTestCase {
    func testAConnectionAlreadyHungUpIsQuiet() throws {
        // Short: a Unix socket's path has 104 bytes at most.
        let folder = URL(fileURLWithPath: "/tmp/search-gone-\(getpid())", isDirectory: true)
        let socket = folder.appendingPathComponent("a.sock")
        defer { try? FileManager.default.removeItem(at: folder) }
        let listener = try XCTUnwrap(AgentControl.listen(folder: folder, socket: socket))
        defer { close(listener) }
        let client = try XCTUnwrap(UnixSocket.connect(socket))
        XCTAssertEqual(write(client, "x\n", 2), 2)
        close(client)

        let fd = accept(listener, nil, nil)
        XCTAssertGreaterThanOrEqual(fd, 0)
        defer { close(fd) }
        var quiet = Int32(0)
        var size = socklen_t(MemoryLayout<Int32>.size)
        XCTAssertEqual(getsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &quiet, &size), 0)
        // Not written to otherwise: it would end the test run.
        guard quiet != 0 else { return XCTFail("a write to it would end the app") }
        XCTAssertEqual(write(fd, "y", 1), -1)
        XCTAssertEqual(errno, EPIPE)
    }
}
