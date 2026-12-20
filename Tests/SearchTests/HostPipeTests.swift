import Darwin
import Foundation
import XCTest
@testable import Search

@available(macOS 15.4, *)
final class HostPipeTests: XCTestCase {
    private var folder: URL!
    private var pids: [URL] = []

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("host-pipe-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        for file in pids {
            if let pid = pid(file) {
                kill(pid, SIGKILL)
            }
        }
        try? FileManager.default.removeItem(at: folder)
    }

    /// A made-up host: `body` is Python run after the helpers, with `read()`
    /// and `send(obj)` speaking Chrome's framing. Its pid goes to the file returned.
    private func host(_ body: String) throws -> (URL, URL) {
        let name = UUID().uuidString
        let pidFile = folder.appendingPathComponent("\(name).pid")
        let script = folder.appendingPathComponent("\(name).py")
        let source = """
        #!/usr/bin/python3
        import json, os, struct, sys, time
        open(\(String(reflecting: pidFile.path)), "w").write(str(os.getpid()))
        def read():
            head = sys.stdin.buffer.read(4)
            if len(head) < 4: return None
            return json.loads(sys.stdin.buffer.read(struct.unpack("<I", head)[0]))
        def send(obj):
            data = json.dumps(obj).encode()
            sys.stdout.buffer.write(struct.pack("<I", len(data)) + data)
            sys.stdout.buffer.flush()
        \(body)
        """
        try source.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        pids.append(pidFile)
        return (script, pidFile)
    }

    private func pid(_ file: URL) -> pid_t? {
        (try? String(contentsOf: file, encoding: .utf8)).flatMap { pid_t($0) }
    }

    private func alive(_ file: URL) -> Bool {
        guard let pid = pid(file) else {
            return false
        }
        return kill(pid, 0) == 0
    }

    private func settle(_ seconds: TimeInterval = 5, until: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if until() {
                return true
            }
            Thread.sleep(forTimeInterval: 0.02)
        }
        return until()
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        private var items: [Any] = []
        func bump() {
            lock.lock()
            value += 1
            lock.unlock()
        }
        func first() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            value += 1
            return value == 1
        }
        var count: Int {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
        func add(_ item: Any) {
            lock.lock()
            items.append(item)
            lock.unlock()
        }
        var all: [Any] {
            lock.lock()
            defer { lock.unlock() }
            return items
        }
    }

    private func pipe(_ script: URL, exits: Counter, messages: Counter? = nil) -> HostPipe {
        let pipe = HostPipe(program: script, origin: "chrome-extension://madeupmadeupmadeupmadeupmadeupma/")
        pipe.onExit = { exits.bump() }
        if let messages {
            pipe.onMessage = { messages.add($0) }
        }
        return pipe
    }

    private func waiting(_ pipe: HostPipe) async throws -> Task<Any?, Error> {
        let task = Task {
            try await pipe.readOne()
        }
        try await Task.sleep(nanoseconds: 100_000_000)
        return task
    }

    private func result(_ task: Task<Any?, Error>, within seconds: Double = 10) async -> Result<Any?, Error> {
        struct TimedOut: Error {}
        let once = Counter()
        return await withCheckedContinuation { (done: CheckedContinuation<Result<Any?, Error>, Never>) in
            let finish: @Sendable (Result<Any?, Error>) -> Void = { outcome in
                if once.first() {
                    done.resume(returning: outcome)
                }
            }
            Task {
                finish(await task.result)
            }
            Task {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
                finish(.failure(TimedOut()))
            }
        }
    }

    // (a)
    func testLargeReplyThenImmediateExitIsDeliveredInFull() async throws {
        let (script, pidFile) = try host("""
        read()
        send({"blob": "x" * 200000})
        """)
        let exits = Counter()
        let pipe = pipe(script, exits: exits)
        try pipe.start()
        let first = try await waiting(pipe)
        let second = try await waiting(pipe)
        try pipe.write(["hello": "made up"])
        let reply = try await result(first).get() as? [String: Any]
        XCTAssertEqual((reply?["blob"] as? String)?.count, 200_000)
        guard case .failure(let error) = await result(second) else {
            return XCTFail("second waiter got a reply")
        }
        XCTAssertEqual(error.localizedDescription, "Native host has exited.")
        XCTAssertTrue(settle { exits.count == 1 })
        XCTAssertTrue(settle { !self.alive(pidFile) })
        pipe.stop()
        XCTAssertEqual(exits.count, 1)
    }

    // (a) with the reader busy: the host has exited while its reply still sits in the pipe.
    func testReplyStillUnreadWhenHostExitsIsDelivered() async throws {
        let (script, _) = try host("""
        send({"first": True})
        time.sleep(0.1)
        send({"blob": "y" * 30000})
        """)
        let exits = Counter()
        let pipe = pipe(script, exits: exits)
        let reply = Counter()
        pipe.onMessage = { [unowned pipe] _ in
            Task {
                do {
                    reply.add(Result<Any?, Error>.success(try await pipe.readOne()))
                } catch {
                    reply.add(Result<
                        Any?,
                        Error
                    >.failure(error))
                }
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        try pipe.start()
        XCTAssertTrue(settle { reply.all.count == 1 })
        let outcome = try XCTUnwrap(reply.all.first as? Result<Any?, Error>)
        XCTAssertEqual(((try? outcome.get()) as? [String: Any])?["blob"].flatMap { ($0 as? String)?.count }, 30_000)
        XCTAssertTrue(settle { exits.count == 1 })
    }

    // (b)
    func testLongLivedHostAnswersEachMessageAndStaysOpenUntilStopped() async throws {
        let (script, pidFile) = try host("""
        while True:
            message = read()
            if message is None: break
            send({"echo": message["n"]})
        """)
        let exits = Counter(), messages = Counter()
        let pipe = pipe(script, exits: exits, messages: messages)
        try pipe.start()
        for n in 0..<5 {
            try pipe.write(["n": n])
        }
        XCTAssertTrue(settle { messages.all.count == 5 })
        XCTAssertEqual(messages.all.compactMap { ($0 as? [String: Any])?["echo"] as? Int }, Array(0..<5))
        try pipe.write(["n": 5])
        XCTAssertTrue(settle { messages.all.count == 6 })
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(exits.count, 0)
        XCTAssertTrue(alive(pidFile))
        pipe.stop()
        XCTAssertTrue(settle { exits.count == 1 })
        XCTAssertTrue(settle { !self.alive(pidFile) })
    }

    // (c)
    func testStopTerminatesRunningHostAndEndsOnce() throws {
        let (script, pidFile) = try host("time.sleep(60)")
        let exits = Counter()
        let pipe = pipe(script, exits: exits)
        try pipe.start()
        XCTAssertTrue(settle { self.alive(pidFile) })
        pipe.stop()
        XCTAssertTrue(settle { exits.count == 1 })
        XCTAssertTrue(settle { !self.alive(pidFile) })
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(exits.count, 1)
    }

    /// How a host ended, for the log (#1122): its status, or the signal
    /// it was stopped with.
    func testTerminationSaysHowTheHostEnded() throws {
        final class Note: @unchecked Sendable {
            private let lock = NSLock()
            private var text: String?
            var value: String? {
                lock.lock()
                defer { lock.unlock() }
                return text
            }
            func set(_ new: String) {
                lock.lock()
                text = new
                lock.unlock()
            }
        }
        let (quitting, _) = try host("sys.exit(3)")
        let quit = Note()
        let first = HostPipe(program: quitting, origin: "chrome-extension://test/")
        first.onTerminated = { quit.set($0) }
        try first.start()
        XCTAssertTrue(settle { quit.value != nil })
        XCTAssertTrue(quit.value?.hasPrefix("status 3, ") == true, quit.value ?? "")

        let (sleeping, pidFile) = try host("time.sleep(60)")
        let stopped = Note()
        let second = HostPipe(program: sleeping, origin: "chrome-extension://test/")
        second.onTerminated = { stopped.set($0) }
        try second.start()
        XCTAssertTrue(settle { self.alive(pidFile) })
        second.stop()
        XCTAssertTrue(settle { stopped.value != nil })
        XCTAssertEqual(stopped.value, "signal \(SIGTERM), stopped by the browser")
    }

    // (d)
    func testStopAfterHostExitedEndsOnceWithoutHanging() throws {
        let (script, pidFile) = try host("send({\"bye\": True})")
        let exits = Counter(), messages = Counter()
        let pipe = pipe(script, exits: exits, messages: messages)
        try pipe.start()
        XCTAssertTrue(settle { self.pid(pidFile) != nil && !self.alive(pidFile) })
        Thread.sleep(forTimeInterval: 0.3)
        pipe.stop()
        XCTAssertTrue(settle { exits.count == 1 })
        Thread.sleep(forTimeInterval: 0.3)
        XCTAssertEqual(exits.count, 1)
    }

    // (e)
    func testHostClosingOutputEndsConnectionAndIsStopped() throws {
        let (script, pidFile) = try host("""
        send({"last": True})
        os.close(1)
        time.sleep(60)
        """)
        let exits = Counter(), messages = Counter()
        let pipe = pipe(script, exits: exits, messages: messages)
        try pipe.start()
        XCTAssertTrue(settle { exits.count == 1 })
        XCTAssertEqual(messages.all.count, 1)
        // SIGTERM ends it, well before the kill would.
        XCTAssertTrue(settle(HostPipe.killGrace * 0.75) { !self.alive(pidFile) })
        pipe.stop()
        Thread.sleep(forTimeInterval: 0.3)
        XCTAssertEqual(exits.count, 1)
    }

    // (e) with a host that ignores SIGTERM: it is killed after the grace.
    func testHostClosingOutputAndIgnoringTermIsKilled() throws {
        let (script, pidFile) = try host("""
        import signal
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
        os.close(1)
        time.sleep(60)
        """)
        let exits = Counter()
        let pipe = pipe(script, exits: exits)
        try pipe.start()
        XCTAssertTrue(settle { exits.count == 1 })
        Thread.sleep(forTimeInterval: HostPipe.killGrace / 2)
        XCTAssertTrue(alive(pidFile))
        XCTAssertTrue(settle(HostPipe.killGrace + 3) { !self.alive(pidFile) })
        XCTAssertEqual(exits.count, 1)
    }

    // A host claiming a message past the cap is cut off and stopped, as in Chrome.
    func testHostClaimingMessagePastCapIsDroppedAndStopped() async throws {
        let (script, pidFile) = try host("""
        read()
        sys.stdout.buffer.write(struct.pack("<I", 0xFFFFFFFF) + b"made up")
        sys.stdout.buffer.flush()
        time.sleep(60)
        """)
        let exits = Counter()
        let pipe = pipe(script, exits: exits)
        try pipe.start()
        let waiter = try await waiting(pipe)
        try pipe.write(["hello": "made up"])
        guard case .failure(let error) = await result(waiter, within: 5) else {
            return XCTFail("waiter got a reply")
        }
        XCTAssertEqual(error.localizedDescription, "Native host has exited.")
        XCTAssertTrue(settle { exits.count == 1 })
        XCTAssertTrue(settle { !self.alive(pidFile) })
        pipe.stop()
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(exits.count, 1)
    }

    // A message exactly at the cap is heard in full.
    func testReplyExactlyAtCapIsDelivered() async throws {
        let (script, _) = try host("""
        read()
        send({"pad": "x" * (\(HostPipe.frameCap) - len(json.dumps({"pad": ""})))})
        """)
        let exits = Counter()
        let pipe = pipe(script, exits: exits)
        try pipe.start()
        let reply = try await result(Task {
            try await pipe.request(["hello": "made up"])
        }).get() as? [String: Any]
        XCTAssertEqual((reply?["pad"] as? String)?.count, HostPipe.frameCap - "{\"pad\": \"\"}".count)
        XCTAssertTrue(settle { exits.count == 1 })
        pipe.stop()
    }

    // (g) a host that exits while a child of its own holds its output open.
    func testHostExitingWithOutputHeldOpenEndsAfterGrace() async throws {
        let childFile = folder.appendingPathComponent("\(UUID().uuidString).pid")
        pids.append(childFile)
        let (script, pidFile) = try host("""
        import subprocess
        child = subprocess.Popen(["/bin/sleep", "30"])
        open(\(String(reflecting: childFile.path)), "w").write(str(child.pid))
        read()
        """)
        let exits = Counter()
        // A one-shot host's: a connected one's lasts while its group runs (see (m)).
        let pipe = HostPipe(
            program: script,
            origin: "chrome-extension://madeupmadeupmadeupmadeupmadeupma/",
            wholeGroup: false
        )
        pipe.onExit = { exits.bump() }
        try pipe.start()
        XCTAssertTrue(settle { self.alive(childFile) })
        let waiter = try await waiting(pipe)
        try pipe.write(["hello": "made up"])
        XCTAssertTrue(settle { !self.alive(pidFile) })
        let exited = Date()
        guard case .failure(let error) = await result(waiter) else {
            return XCTFail("waiter got a reply")
        }
        XCTAssertEqual(error.localizedDescription, "Native host has exited.")
        XCTAssertLessThan(Date().timeIntervalSince(exited), HostPipe.exitGrace + 1)
        XCTAssertEqual(exits.count, 1)
        XCTAssertTrue(alive(childFile))
        // Ended as a host whose output closed is: its input is closed too.
        XCTAssertTrue(settle { (try? pipe.write(["after": true])) == nil })
        XCTAssertThrowsError(try pipe.write(["after": true])) {
            XCTAssertEqual(
                $0.localizedDescription,
                "Native host has exited."
            )
        }
        pipe.stop()
        XCTAssertEqual(exits.count, 1)
    }

    // A one-shot message gives back every descriptor it took: an extension
    // asking its app now and then for hours ran Search out of them, and a
    // pipe that couldn't be made took the browser down on its first write.
    func testOneShotRequestsLeaveNoDescriptorsBehind() async throws {
        let (script, _) = try host("""
        send({"echo": read()["n"]})
        """)
        func open() -> Int {
            (try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count) ?? -1
        }
        // One round first, for what Foundation keeps for good.
        for n in 0..<41 {
            if n == 1 {
                try await Task.sleep(nanoseconds: UInt64((HostPipe.killGrace + 0.5) * 1e9))
            }
            let before = n == 1 ? open() : nil
            let pipe = HostPipe(
                program: script,
                origin: "chrome-extension://madeupmadeupmadeupmadeupmadeupma/",
                wholeGroup: false
            )
            try pipe.start()
            let reply = try await pipe.request(["n": n]) as? [String: Int]
            XCTAssertEqual(reply?["echo"], n)
            pipe.stop()
            if let before {
                baseline = before
            }
        }
        try await Task.sleep(nanoseconds: UInt64((HostPipe.killGrace + 1) * 1e9))
        XCTAssertLessThanOrEqual(open(), baseline + 2, "descriptors left open by 40 one-shot messages")
    }
    private var baseline = 0

    // With no descriptor left, the host can't start, and Search goes on:
    // Foundation's Pipe gave back nothing there, and writing to it crashed.
    func testNoDescriptorsLeftRefusesTheHostWithoutCrashing() throws {
        let (script, _) = try host("""
        send({"echo": read()["n"]})
        """)
        var limit = rlimit()
        XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &limit), 0)
        let saved = limit
        var fillers: [Int32] = []
        let pipe: HostPipe
        do {
            defer {
                fillers.forEach { close($0) }
                var back = saved
                setrlimit(RLIMIT_NOFILE, &back)
            }
            let open = (try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count) ?? 64
            limit.rlim_cur = rlim_t(open + 8)
            XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &limit), 0)
            while true {
                let fd = Darwin.open("/dev/null", O_RDONLY)
                if fd < 0 {
                    break
                }
                fillers.append(fd)
            }
            pipe = HostPipe(
                program: script,
                origin: "chrome-extension://madeupmadeupmadeupmadeupmadeupma/",
                wholeGroup: false
            )
            XCTAssertThrowsError(try pipe.start()) {
                XCTAssertEqual(
                    $0.localizedDescription,
                    "Native host could not start: Search has no file descriptors left."
                )
            }
            XCTAssertThrowsError(try pipe.write(["n": 1])) {
                XCTAssertEqual(
                    $0.localizedDescription,
                    "Native host has exited."
                )
            }
            pipe.stop()
        }
        // And once there are descriptors again, a new one runs as ever.
        let again = HostPipe(
            program: script,
            origin: "chrome-extension://madeupmadeupmadeupmadeupmadeupma/",
            wholeGroup: false
        )
        let exits = Counter()
        again.onExit = { exits.bump() }
        try again.start()
        try again.write(["n": 2])
        XCTAssertTrue(settle { exits.count == 1 })
        again.stop()
    }

    // (h) a host that answers at once is always heard.
    func testRequestToQuickHostAlwaysGetsTheReply() async throws {
        let (script, _) = try host("""
        send({"echo": read()["n"]})
        """)
        for n in 0..<30 {
            let exits = Counter()
            let pipe = pipe(script, exits: exits)
            try pipe.start()
            let reply = try await result(Task {
                try await pipe.request(["n": n])
            }, within: 5).get() as? [String: Any]
            XCTAssertEqual(reply?["echo"] as? Int, n)
            pipe.stop()
        }
    }

    // (h) once ended, a request or read fails at once rather than waiting.
    func testRequestAfterEndFailsAtOnce() async throws {
        let (script, _) = try host("pass")
        let exits = Counter()
        let pipe = pipe(script, exits: exits)
        try pipe.start()
        XCTAssertTrue(settle { exits.count == 1 })
        for task in [Task {
            try await pipe.request(["n": 1])
        }, Task {
            try await pipe.readOne()
        }] {
            guard case .failure(let error) = await result(task, within: 1) else {
                return XCTFail("got a reply")
            }
            XCTAssertEqual(error.localizedDescription, "Native host has exited.")
        }
        pipe.stop()
    }

    // (f)
    func testHostExitingSilentlyFailsWaiters() async throws {
        let (script, _) = try host("read()")
        let exits = Counter()
        let pipe = pipe(script, exits: exits)
        try pipe.start()
        let waiter = try await waiting(pipe)
        try pipe.write(["hello": "made up"])
        guard case .failure(let error) = await result(waiter) else {
            return XCTFail("waiter got a reply")
        }
        XCTAssertEqual(error.localizedDescription, "Native host has exited.")
        XCTAssertTrue(settle { exits.count == 1 })
        pipe.stop()
        XCTAssertEqual(exits.count, 1)
    }

    // (i) idea 1549: a host that hands its work to a child and exits at
    // once. The child keeps the host's input and output and ignores both
    // SIGTERM and its input's end; it is stopped with its host's group, and
    // a moment later is no longer running. Before, it ran on as a child of
    // launchd, one more at each connection.
    private func handover(_ childFile: URL) -> String {
        """
        import signal
        if os.fork() == 0:
            signal.signal(signal.SIGTERM, signal.SIG_IGN)
            open(\(String(reflecting: childFile.path)), "w").write(str(os.getpid()))
            while read() is not None: pass
            while True: time.sleep(60)
        time.sleep(0.05)
        """
    }

    // (m) idea 1689: the child a connected host handed over to keeps the
    // connection, as in Chrome, where it ends when the output closes: past
    // the exit grace it still hears and answers. 1.0.24 ended it 1.5 s in
    // and stopped the child. Once the port goes, it goes with its group.
    func testChildAConnectedHostHandedOverToKeepsTheConnection() async throws {
        let childFile = folder.appendingPathComponent("child.pid")
        pids.append(childFile)
        let (script, pidFile) = try host("""
        import signal
        if os.fork() == 0:
            signal.signal(signal.SIGTERM, signal.SIG_IGN)
            open(\(String(reflecting: childFile.path)), "w").write(str(os.getpid()))
            while True:
                m = read()
                if m is None: break
                send({"echo": m["n"], "from": os.getpid()})
            while True: time.sleep(60)
        time.sleep(0.05)
        """)
        let exits = Counter()
        let pipe = pipe(script, exits: exits)
        try pipe.start()
        XCTAssertTrue(settle { self.alive(childFile) && !self.alive(pidFile) }, "the host handed over and exited")
        try await Task.sleep(for: .seconds(HostPipe.exitGrace + 1))
        XCTAssertEqual(exits.count, 0, "the connection ended with the host's exit")
        for n in 0..<3 {
            let reply = try await result(Task {
                try await pipe.request(["n": n])
            }, within: 5).get() as? [String: Any]
            XCTAssertEqual(reply?["echo"] as? Int, n)
            XCTAssertEqual((reply?["from"] as? Int).map { pid_t($0) }, pid(childFile))
        }
        pipe.stop()
        XCTAssertTrue(settle(HostPipe.killGrace + 3) { !self.alive(childFile) }, "its child was left running")
        XCTAssertTrue(settle { exits.count == 1 })
    }

    // (m) and once the child it handed over to ends, so does the connection.
    func testConnectionEndsWhenTheChildHandedOverToEnds() async throws {
        let childFile = folder.appendingPathComponent("child.pid")
        pids.append(childFile)
        let (script, _) = try host("""
        if os.fork() == 0:
            open(\(String(reflecting: childFile.path)), "w").write(str(os.getpid()))
            m = read()
            send({"bye": m["n"]})
            os._exit(0)
        time.sleep(0.05)
        """)
        let exits = Counter()
        let pipe = pipe(script, exits: exits)
        try pipe.start()
        XCTAssertTrue(settle { self.alive(childFile) })
        try await Task.sleep(for: .seconds(HostPipe.exitGrace + 0.5))
        XCTAssertEqual(exits.count, 0)
        let reply = try await result(Task {
            try await pipe.request(["n": 7])
        }, within: 5).get() as? [String: Any]
        XCTAssertEqual(reply?["bye"] as? Int, 7)
        XCTAssertTrue(settle { exits.count == 1 }, "the connection outlived its last process")
        pipe.stop()
        XCTAssertEqual(exits.count, 1)
    }

    func testStoppingAfterTheHostExitedStopsWhatItLeft() throws {
        let childFile = folder.appendingPathComponent("child.pid")
        pids.append(childFile)
        let (script, pidFile) = try host(handover(childFile))
        let pipe = pipe(script, exits: Counter())
        try pipe.start()
        XCTAssertTrue(settle { self.alive(childFile) && !self.alive(pidFile) })
        // The port goes before the exit grace is up.
        pipe.stop()
        XCTAssertTrue(settle(HostPipe.killGrace + 3) { !self.alive(childFile) }, "its child was left running")
    }

    // (j) idea 1549: Search quitting stops every host at once, one that
    // ignores SIGTERM and its input's end included, and what a host left.
    func testStopAllEndsEveryHostAtOnce() throws {
        let (stubborn, stubbornPid) = try host("""
        import signal
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
        while read() is not None: pass
        while True: time.sleep(60)
        """)
        let childFile = folder.appendingPathComponent("child.pid")
        pids.append(childFile)
        let (handing, _) = try host(handover(childFile))
        let first = pipe(stubborn, exits: Counter()), second = pipe(handing, exits: Counter())
        try first.start()
        try second.start()
        XCTAssertTrue(settle { self.alive(stubbornPid) && self.alive(childFile) })
        let began = Date()
        HostPipe.stopAll()
        XCTAssertLessThan(Date().timeIntervalSince(began), 1)
        XCTAssertTrue(settle(1) { !self.alive(stubbornPid) && !self.alive(childFile) }, "a host outlived the quit")
    }
}

@available(macOS 15.4, *)
extension HostPipeTests {
    // (k) idea 1549 review: a quit never waits on a write stuck on a host
    // that doesn't read. The write holds the input's lock until the host is
    // signalled; stopAll took that lock before signalling, and Search hung
    // in applicationWillTerminate.
    func testStopAllIsNotHeldByAWriteStuckOnAHostThatDoesNotRead() throws {
        let (deaf, deafPid) = try host("""
        while True: time.sleep(60)
        """)
        let pipe = HostPipe(program: deaf, origin: "chrome-extension://madeupmadeupmadeupmadeupmadeupma/")
        try pipe.start()
        XCTAssertTrue(settle { self.alive(deafPid) })
        let big = String(repeating: "x", count: 500_000)
        DispatchQueue.global().async { try? pipe.write(big) }
        Thread.sleep(forTimeInterval: 0.3)
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            HostPipe.stopAll()
            done.signal()
        }
        XCTAssertEqual(done.wait(timeout: .now() + 2), .success, "the quit waited on a stuck write")
        XCTAssertTrue(settle(2) { !self.alive(deafPid) })
    }

    // (l) idea 1549 review: runtime.sendNativeMessage hosts are stopped as
    // in Chrome, by their pid only. One that starts a program for the user
    // (a player, an editor) and answers leaves that program running.
    func testOneShotHostLeavesWhatItStartedRunning() async throws {
        let childFile = folder.appendingPathComponent("launched.pid")
        pids.append(childFile)
        let (script, _) = try host("""
        if os.fork() == 0:
            os.close(0); os.close(1)
            open(\(String(reflecting: childFile.path)), "w").write(str(os.getpid()))
            while True: time.sleep(60)
        read()
        send({"ok": True})
        """)
        let pipe = HostPipe(
            program: script,
            origin: "chrome-extension://madeupmadeupmadeupmadeupmadeupma/",
            wholeGroup: false
        )
        try pipe.start()
        let reply = try await pipe.request(["go": 1])
        pipe.stop()
        XCTAssertEqual((reply as? [String: Any])?["ok"] as? Bool, true)
        XCTAssertTrue(settle { self.alive(childFile) })
        try await Task.sleep(for: .seconds(HostPipe.killGrace + 0.5))
        XCTAssertTrue(alive(childFile), "what the host started was stopped with it")
    }
}

// (n) A connected host's child that leaves the host's process group — a
// session of its own (setsid), as a program going to the background makes —
// was out of reach of the group's signals: once the port went it ran on,
// parent pid 1, ignoring the end of its input, one more at each connection
// (74 of 1Password's helper in a day). And Search's own ends of each pipe
// stayed open for as long as anything held the connection object.
@available(macOS 15.4, *)
extension HostPipeTests {
    /// A host whose child leaves the group, ignores SIGTERM and the end of
    /// its input, and answers until then; `twice` forks once more after the
    /// setsid, as a daemon does. The host itself exits at once.
    private func escaping(_ childFile: URL, twice: Bool = false) -> String {
        """
        import signal
        if os.fork() == 0:
            os.setsid()
            if \(twice ? "True" : "False") and os.fork() != 0: os._exit(0)
            signal.signal(signal.SIGTERM, signal.SIG_IGN)
            open(\(String(reflecting: childFile.path)) + ".tmp", "w").write(str(os.getpid()))
            os.rename(\(String(reflecting: childFile.path)) + ".tmp", \(String(reflecting: childFile.path)))
            while True:
                m = read()
                if m is None: break
                send({"echo": m["n"], "from": os.getpid()})
            while True: time.sleep(60)
        time.sleep(0.05)
        """
    }

    private func openDescriptors() -> Int {
        (try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count) ??
            -1
    }

    func testAChildThatLeftTheGroupKeepsTheConnectionAndGoesWithThePort() async throws {
        let childFile = folder.appendingPathComponent("child.pid")
        pids.append(childFile)
        let (script, pidFile) = try host(escaping(childFile))
        let exits = Counter()
        let pipe = pipe(script, exits: exits)
        try pipe.start()
        XCTAssertTrue(settle { self.alive(childFile) && !self.alive(pidFile) }, "the host handed over and exited")
        let child = try XCTUnwrap(pid(childFile))
        XCTAssertNotEqual(getpgid(child), pid(pidFile), "the child is meant to have left the host's group")
        // The same program, started after the host, holding nothing of the
        // connection: never signalled.
        let (bystanderScript, bystanderPid) = try host("""
        import signal
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
        while True: time.sleep(60)
        """)
        let bystander = Process()
        bystander.executableURL = bystanderScript
        bystander.standardInput = FileHandle.nullDevice
        bystander.standardOutput = FileHandle.nullDevice
        try bystander.run()
        defer {
            if bystander.isRunning {
                kill(bystander.processIdentifier, SIGKILL)
            }
        }
        XCTAssertTrue(settle { self.alive(bystanderPid) })
        try await Task.sleep(for: .seconds(HostPipe.exitGrace + 1))
        XCTAssertEqual(exits.count, 0, "the connection ended with the host's exit")
        let reply = try await result(Task {
            try await pipe.request(["n": 3])
        }, within: 5).get() as? [String: Any]
        XCTAssertEqual(reply?["echo"] as? Int, 3)
        XCTAssertEqual((reply?["from"] as? Int).map { pid_t($0) }, child)
        pipe.stop()
        XCTAssertTrue(
            settle(HostPipe.killGrace + 3) { !self.alive(childFile) },
            "the child outside the group was left running"
        )
        XCTAssertTrue(alive(bystanderPid), "a process that held nothing of the connection was stopped")
    }

    func testADaemonizedGrandchildIsStoppedWhenSearchQuits() throws {
        let childFile = folder.appendingPathComponent("grandchild.pid")
        pids.append(childFile)
        let (script, _) = try host(escaping(childFile, twice: true))
        let pipe = pipe(script, exits: Counter())
        try pipe.start()
        XCTAssertTrue(settle { self.alive(childFile) })
        // Gone from the host's view: no exit grace runs out meanwhile.
        HostPipe.stopAll()
        XCTAssertTrue(settle(1) { !self.alive(childFile) }, "a daemonized grandchild outlived the quit")
        withExtendedLifetime(pipe) {}
    }

    // Connect after connect, each host stubborn (SIGTERM and the end of its
    // input ignored) or leaving a child outside its group, and every
    // connection object kept, as a port WebKit keeps would: afterwards no
    // host or child runs (nor waits unreaped: a zombie still answers
    // kill 0) and Search holds no more descriptors than before.
    func testManyConnectionsLeaveNoProcessAndNoDescriptor() async throws {
        let stubborn = """
        import signal
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
        while True:
            m = read()
            if m is None: break
            send({"echo": m["n"]})
        while True: time.sleep(60)
        """
        var kept: [HostPipe] = []
        var files: [URL] = []
        var baseline = 0
        for n in 0..<24 {
            if n == 1 {
                try await Task.sleep(for: .seconds(HostPipe.killGrace + 1))
                baseline = openDescriptors()
            }
            let pipe: HostPipe
            if n % 2 == 0 {
                pipe = HostPipe(
                    program: try host(stubborn).0,
                    origin: "chrome-extension://madeupmadeupmadeupmadeupmadeupma/"
                )
            } else {
                let childFile = folder.appendingPathComponent("child-\(n).pid")
                pids.append(childFile)
                files.append(childFile)
                let (script, _) = try host(escaping(childFile))
                pipe = HostPipe(program: script, origin: "chrome-extension://madeupmadeupmadeupmadeupmadeupma/")
            }
            try pipe.start()
            let reply = try await result(Task {
                try await pipe.request(["n": n])
            }, within: 10).get() as? [String: Any]
            XCTAssertEqual(reply?["echo"] as? Int, n)
            pipe.stop()
            kept.append(pipe)
        }
        try await Task.sleep(for: .seconds(HostPipe.killGrace + 1))
        let left = (pids + files).filter { alive($0) }
        XCTAssertTrue(
            settle(5) { (self.pids + files).allSatisfy { !self.alive($0) } },
            "processes left: \(left.map(\.lastPathComponent))"
        )
        XCTAssertLessThanOrEqual(openDescriptors(), baseline + 2, "descriptors left open by 24 connections")
        withExtendedLifetime(kept) {}
    }
}
