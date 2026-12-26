import AppKit
import XCTest
@testable import Search

/// A script stopped before its answer came (Ctrl-C, a shell's timeout) has
/// closed its end when the bench writes to it. Without SO_NOSIGPIPE on the
/// bench's side that write ends the process: here the whole test run,
/// anywhere else Search.
@MainActor
final class BenchClientGoneTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testAScriptGoneBeforeItsAnswerLeavesTheBenchRunning() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        Browsers.register(browser)
        defer { Browsers.discard(browser) }
        Bench.shared.start(for: browser)
        defer { Bench.shared.stop() }
        XCTAssertTrue(Bench.shared.running)

        // Gone before the bench took the connection: nothing turns the main
        // run loop, which the bench is on, in between.
        let early = connected()
        ask(early)
        close(early)

        // Gone after it, before the answer. Connections are taken in order:
        // once a later one has its answer, this one was taken.
        let late = connected()
        XCTAssertNotNil(try answer()["tabs"])
        ask(late)
        close(late)

        // The next one still gets its answer.
        XCTAssertNotNil(try answer()["tabs"])
    }

    /// What a script that waits is told.
    private func answer() throws -> [String: Any] {
        let fd = connected()
        defer { close(fd) }
        ask(fd)
        var said = Data()
        let until = Date().addingTimeInterval(10)
        while !said.contains(0x0A), Date() < until {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            var chunk = [UInt8](repeating: 0, count: 4096)
            let count = recv(fd, &chunk, chunk.count, MSG_DONTWAIT)
            if count > 0 { said.append(contentsOf: chunk[0..<count]) }
        }
        return try XCTUnwrap(JSONSerialization.jsonObject(with: said) as? [String: Any])
    }

    private func connected() -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let room = MemoryLayout.size(ofValue: address.sun_path)
        _ = withUnsafeMutablePointer(to: &address.sun_path) { sun in
            sun.withMemoryRebound(to: CChar.self, capacity: room) { strlcpy($0, Bench.socket.path, room) }
        }
        let joined = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        XCTAssertEqual(joined, 0)
        return fd
    }

    private func ask(_ fd: Int32) {
        let request = Data("{\"do\":\"tabs\"}\n".utf8)
        XCTAssertEqual(request.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }, request.count)
    }
}
