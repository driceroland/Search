import Darwin
import Foundation

typealias Object = [String: Any]

struct Failure: Error {
    let code: String
    let message: String

    init(_ code: String, _ message: String) {
        self.code = code
        self.message = message
    }
}

/// One local socket per stdio session. Listing tools never opens Search or
/// prompts the person. Only Search can grant access to a page.
final class Connection {
    var client = "MCP client"
    private var fd: Int32 = -1
    private var sequence = 0
    private var asking: Int?
    private var buffer = Data()
    private let stopped = Failure("stopped", "Search disconnected. Ask the person before reconnecting.")

    deinit { disconnect() }

    func disconnect() {
        if fd >= 0 { close(fd) }
        fd = -1
        buffer.removeAll()
        asking = nil
    }

    private func connect() throws {
        var folder = "Search"
        if let probe = ProcessInfo.processInfo.environment["SEARCH_PROBE"] {
            let name = probe.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
            folder += " (\(name.isEmpty || name == "1" ? "test" : name))"
        }
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/\(folder)/Agent").path
        let path = dir + "/agent.sock"
        let offline = Failure("not_listening", "Open Search and enable coding agents in Settings → About → Developer.")
        var room = stat(), endpoint = stat()
        guard lstat(dir, &room) == 0, lstat(path, &endpoint) == 0 else { throw offline }
        guard room.st_uid == getuid(), room.st_mode & S_IFMT == S_IFDIR, room.st_mode & 0o077 == 0,
              endpoint.st_uid == getuid(), endpoint.st_mode & S_IFMT == S_IFSOCK else {
            throw Failure("not_search", "The local socket or its containing directory is unsafe.")
        }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        guard path.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else { throw offline }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw offline }
        let result = withUnsafePointer(to: &address) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        var uid = uid_t(), gid = gid_t()
        guard result == 0, getpeereid(fd, &uid, &gid) == 0, uid == getuid() else {
            disconnect()
            throw offline
        }
        var timeout = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        asking = try send(["do": "hello", "client": client])
    }

    private func send(_ object: Object) throws -> Int {
        sequence += 1
        var request = object
        request["n"] = sequence
        var data = try JSONSerialization.data(withJSONObject: request)
        data.append(10)
        try data.withUnsafeBytes { bytes in
            var sent = 0
            while sent < bytes.count {
                let n = write(fd, bytes.baseAddress!.advanced(by: sent), bytes.count - sent)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { throw stopped }
                sent += n
            }
        }
        return sequence
    }

    private func receive(_ number: Int, seconds: Double) throws -> Object {
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        var scratch = [UInt8](repeating: 0, count: 65536)
        while true {
            if let end = buffer.firstIndex(of: 10) {
                let line = buffer.prefix(upTo: end)
                buffer.removeSubrange(...end)
                guard var reply = try JSONSerialization.jsonObject(with: line) as? Object else { throw stopped }
                if let n = reply.removeValue(forKey: "n") as? Int, n != number { continue }
                return reply
            }
            guard buffer.count <= 32 * 1024 * 1024 else { throw Failure("too_large", "Response too large.") }
            let remaining = max(0, deadline - ProcessInfo.processInfo.systemUptime)
            var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&descriptor, 1, Int32(remaining * 1000))
            if ready < 0 && errno == EINTR { continue }
            if ready == 0 {
                if asking != nil { throw Failure("pending", "Search is waiting for approval. Wait for the person before retrying.") }
                throw Failure("timeout", "Search took too long. Check the page before repeating any action.")
            }
            guard ready > 0 else { throw stopped }
            let count = read(fd, &scratch, scratch.count)
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { throw stopped }
            buffer.append(contentsOf: scratch.prefix(count))
        }
    }

    // Search sends one last, unnumbered line before closing an idle
    // session. Read it before sending anything: never replay a tool call,
    // reconnect on Stop, or interrupt a pending approval.
    private func checkIdle() throws {
        guard fd >= 0, asking == nil else { return }
        var socket = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        guard !buffer.isEmpty || poll(&socket, 1, 0) > 0 else { return }
        let notice = try receive(0, seconds: 1)
        guard let error = notice["error"] as? Object, error["code"] as? String == "idle" else { throw stopped }
        disconnect()
    }

    func ask(_ request: Object) throws -> Object {
        do {
            try checkIdle()
            if fd < 0 { try connect() }
            if let asking {
                let permission = try receive(asking, seconds: 45)
                self.asking = nil
                if permission["error"] != nil { disconnect(); return permission }
                guard permission["allowed"] as? Bool == true else {
                    throw Failure("not_allowed", "Search did not grant access.")
                }
            }
            return try receive(send(request), seconds: 50)
        } catch let failure as Failure where failure.code == "pending" {
            throw failure
        } catch {
            disconnect()
            throw error
        }
    }
}
