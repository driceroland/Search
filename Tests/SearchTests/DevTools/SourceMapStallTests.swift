import AppKit
import WebKit
import XCTest
@testable import Search

private typealias PageTab = Search.Tab

/// How long Search's main thread stops while Developer Tools Full loads a
/// large app's source map, in the built package on a real page: a
/// 15 MB map fetched from beside its script, the same map inline as a data:
/// URL (WebKit's event names only "data:", so the whole script comes back
/// through the inspector), and the script with no map, for what navigating
/// costs anyway. It prints each page's longest stall; run it against a
/// package built before a change and one after.
///
/// Needs the packages built first, as DevToolsFullTests does:
/// `SEARCH_SIGN_IDENTITY=- ./build.sh release devtools`, then
/// `SEARCH_TEST_DEVTOOLS=build/devtools swift test --filter SourceMapStallTests`, on its own:
/// a package, once loaded, stays for the process.
@MainActor
final class SourceMapStallTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private var server: LocalPageServer!
    private var browser: Browser!
    private var window: NSWindow!
    private var tab: PageTab?
    private var scratch: URL!

    private var packages: DevToolsPackages {
        .shared
    }

    override func setUp() async throws {
        guard ProcessInfo.processInfo.environment["SEARCH_TEST_DEVTOOLS"] != nil else {
            throw XCTSkip("SEARCH_TEST_DEVTOOLS names no built package")
        }
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        server = try LocalPageServer(Self.pages())
        browser = Browser(record: WindowRecord())
        window = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: 1100, height: 900),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        browser.window = window
        scratch = TestWorld.home.appendingPathComponent("devtools-maps-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        DevToolsPackages.requireRelease = false
    }

    override func tearDown() async throws {
        guard let server, let window, let browser else {
            return try await super.tearDown()
        }
        packages.remove("full")
        packages.offered = []
        if let tab {
            browser.close(tab)
        }
        server.stop()
        window.orderOut(nil)
        window.close()
        if let scratch {
            try? FileManager.default.removeItem(at: scratch)
        }
        try await super.tearDown()
    }

    func testTheLongestStallWhileALargeMapLoads() async throws {
        let full = try XCTUnwrap(try localPackage("DevToolsFull"))
        packages.offered = [full]
        if packages.installed["full"] == nil {
            packages.install("full")
        }
        try await waitUntil(timeout: 60) {
            self.packages.states["full"] == .idle && self.packages.installed["full"] != nil
        }

        let tab = try await open("/blank")
        browser.toggleInspector()
        let ready = try await perform("ready", [:], tab)
        XCTAssertEqual(ready["ready"] as? Bool, true, "the inspector connected: \(ready)")
        _ = try await perform("sources.list", [:], tab)

        var report: [String] = []
        for (path, label, mapped) in [
            ("/nomap", "no map", false),
            ("/fetched", "fetched map", true),
            ("/inline", "inline map", true),
        ] {
            // Each map names sources of its own, so the last page's can't answer for this one's.
            let authored = server.url("/src\(path)/module0.js").absoluteString
            let ticker = Task { @MainActor () -> Duration in
                var last = ContinuousClock.now, longest = Duration.zero
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(2))
                    let now = ContinuousClock.now
                    longest = max(longest, now - last)
                    last = now
                }
                return longest
            }
            let started = ContinuousClock.now
            tab.go(to: server.url(path))
            var loaded = true
            if mapped {
                // A map that never loads is reported with the rest, then failed.
                loaded = false
                while ContinuousClock.now - started < .seconds(120) {
                    let files = try await perform("sources.list", [:], tab)["authored"] as? [String] ?? []
                    if files.contains(authored) {
                        loaded = true
                        break
                    }
                    try await Task.sleep(for: .milliseconds(50))
                }
            } else {
                try await waitUntil(timeout: 30) { tab.committed == self.server.url(path) && !tab.web.isLoading }
                try await Task.sleep(for: .seconds(2))
            }
            let took = ContinuousClock.now - started
            ticker.cancel()
            let longest = await ticker.value
            XCTAssertTrue(loaded, "\(label) didn't load in 120 s")
            report.append(
                "\(label): \(loaded ? "loaded" : "NOT loaded") in \(took.formatted(.units(allowed: [.milliseconds]))), "
                    + "longest main-thread stall \(longest.formatted(.units(allowed: [.milliseconds])))"
            )
        }
        print(
            "SourceMapStallTests (\(Self.sources) sources, \(Self.map("x").count / 1_000_000) MB map):\n  "
                + report.joined(separator: "\n  ")
        )
    }

    // MARK: - helpers, as DevToolsFullTests has them

    private func localPackage(_ product: String) throws -> DevToolsOffer? {
        let folder = try XCTUnwrap(ProcessInfo.processInfo.environment["SEARCH_TEST_DEVTOOLS"])
        let built = URL(fileURLWithPath: folder)
        let data = try Data(contentsOf: built.appendingPathComponent("\(product).entry.json"))
        var entry = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let zip = scratch.appendingPathComponent(try XCTUnwrap(entry["file"] as? String))
        try FileManager.default.copyItem(at: built.appendingPathComponent(zip.lastPathComponent), to: zip)
        entry["file"] = nil
        entry["url"] = zip.absoluteString
        return DevToolsOffer(json: entry, link: { ($0 as? String).flatMap(URL.init(string:)) })
    }

    private func perform(_ command: String, _ arguments: [String: Any], _ tab: PageTab) async throws -> [String: Any] {
        let plugin = try XCTUnwrap(
            packages.plugin("full"),
            "the package loads: \(String(describing: packages.states["full"]))"
        )
        return await withCheckedContinuation { done in
            plugin.perform(command, arguments: arguments, webView: tab.web) { done.resume(returning: $0) }
        }
    }

    private func open(_ path: String) async throws -> PageTab {
        let tab = browser.open(URL(string: "about:blank")!, foreground: true)
        self.tab = tab
        window.contentView = tab.web
        tab.go(to: server.url(path))
        try await waitUntil { tab.committed == self.server.url(path) && !tab.loading && !tab.web.isLoading }
        return tab
    }

    private func waitUntil(
        timeout: TimeInterval = 15,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: @MainActor () async -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if await condition() {
                return
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("timed out", file: file, line: line)
        throw CancellationError()
    }

    // MARK: - pages

    /// About 3 KB of mappings per source: 5,000 make the 15 MB map a large app has.
    static let sources = 5000

    /// One compiled line of 600 segments per source, the first 50 sources ignore-listed;
    /// its sources under src/`folder`/.
    static func map(_ folder: String) -> Data {
        let rest = String(repeating: ",CAAC", count: 599)
        let json: [String: Any] = [
            "version": 3,
            "sources": (0..<sources).map { "src/\(folder)/module\($0).js" },
            "mappings": (0..<sources).map { ($0 == 0 ? "AAAA" : "ACAA") + rest }.joined(separator: ";"),
            "ignoreList": Array(0..<50),
        ]
        return (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
    }

    static func pages() -> [String: LocalPageServer.Page] {
        let script = "window.ready = true;\n"
        let html = { (src: String) in
            LocalPageServer.Page(
                type: "text/html; charset=utf-8",
                body: "<!doctype html><title>maps</title><script src=\"\(src)\"></script>"
            )
        }
        return [
            "/blank": .init(type: "text/html; charset=utf-8", body: "<!doctype html><title>blank</title>"),
            "/nomap": html("/nomap.js"),
            "/nomap.js": .init(type: "text/javascript", body: script),
            "/fetched": html("/fetched.js"),
            "/fetched.js": .init(type: "text/javascript", body: script + "//# sourceMappingURL=fetched.js.map\n"),
            "/fetched.js.map": .init(type: "application/json", body: "", bytes: map("fetched")),
            "/inline": html("/inline.js"),
            "/inline.js": .init(
                type: "text/javascript",
                body: script
                    + "//# sourceMappingURL=data:application/json;base64,\(map("inline").base64EncodedString())\n"
            ),
        ]
    }
}
