import AppKit
import WebKit
import XCTest
@testable import Search

/// Files a page makes itself and saves by clicking a link of its own, as a
/// bank's statement does: a blob: address let go the moment it was clicked.
@MainActor
final class PageMadeDownloadTests: XCTestCase {
    private var browser: Browser!
    private var server: LocalDownloadServer!
    private var window: NSWindow!
    private var root: URL!
    private var tab: Search.Tab!

    override class func setUp() { TestWorld.enter(); super.setUp() }

    override func setUp() async throws {
        try await super.setUp()
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        server = try LocalDownloadServer()
        root = FileManager.default.temporaryDirectory.appendingPathComponent("Search-page-made-\(UUID().uuidString)", isDirectory: true)
        for name in ["downloads", "picked"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        browser = Browser(record: WindowRecord())
        browser.prefs.downloads = root.appendingPathComponent("downloads")
        browser.prefs.asksWhereToSave = false
        browser.loot.forgetAll()
        window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 700, height: 680),
                          styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        browser.window = window
        tab = browser.open(URL(string: "about:blank")!, foreground: true)
        window.contentView = tab.web
        tab.go(to: server.url("/page"))
        try await wait { self.tab.committed == self.server.url("/page") && !self.tab.loading }
    }

    override func tearDown() async throws {
        for entry in browser.fetches.entries { browser.cancelDownload(entry) }
        browser.close(tab)
        browser.loot.forgetAll()
        Browser.picksForTest = nil
        Browser.checksFolderForTest = nil
        server.stop()
        window.close()
        try? refuse(false)
        try? FileManager.default.removeItem(at: root)
        try await super.tearDown()
    }

    func testAPagesFileLetGoAtOnceIsSavedAndLeavesNothingBehind() async throws {
        try await save("statement.txt")
        try await wait { self.browser.loot.kept.count == 1 }
        try await save("statement.txt")
        try await wait { self.browser.loot.kept.count == 2 }
        XCTAssertEqual(try names("downloads"), ["statement 2.txt", "statement.txt"])
        for keep in browser.loot.kept { XCTAssertEqual(try Data(contentsOf: keep.url).count, 166_000) }
        XCTAssertTrue(browser.fetches.entries.isEmpty)
        XCTAssertTrue(browser.stagedDownloads.isEmpty)
        XCTAssertEqual(leftBehind(), [])
    }

    func testAFolderThatRefusesThePagesFileAsksWhereAndKeepsTheFile() async throws {
        // The check before the download passes, as under macOS's Files and
        // Folders; the write is what is refused.
        Browser.checksFolderForTest = { _ in true }
        try refuse(true)
        var asked = 0
        let picked = root.appendingPathComponent("picked")
        Browser.picksForTest = { asked += 1; return picked.appendingPathComponent($0) }
        try await save("statement.txt")
        try await wait { self.browser.loot.kept.count == 1 || self.browser.fetches.entries.contains { $0.state == .failed } }
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(try names("picked"), ["statement.txt"])
        XCTAssertEqual(browser.prefs.downloads.standardizedFileURL.path, picked.standardizedFileURL.path)
        XCTAssertEqual(leftBehind(), [])
    }

    func testTheQuestionCancelledFailsTheDownloadAndLeavesNothing() async throws {
        Browser.checksFolderForTest = { _ in true }
        try refuse(true)
        var asked = 0
        Browser.picksForTest = { _ in asked += 1; return nil }
        try await save("statement.txt")
        try await wait { self.browser.fetches.entries.contains { $0.state == .failed } }
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(browser.announcement, "Download failed")
        XCTAssertTrue(browser.loot.kept.isEmpty)
        XCTAssertTrue(browser.downloading.isEmpty)
        XCTAssertEqual(leftBehind(), [])
    }

    func testAPrivateTabsFileNeverGoesThroughTheTemporaryFolder() async throws {
        browser.openShy(server.url("/page"))
        let shy = try XCTUnwrap(browser.tabs.first { $0.shy })
        defer { browser.close(shy) }
        window.contentView = shy.web
        try await wait { shy.committed == self.server.url("/page") && !shy.loading }
        try await save("private.txt", in: shy)
        try await wait { (try? self.names("downloads")) == ["private.txt"] && self.browser.downloading.isEmpty }
        XCTAssertTrue(browser.loot.kept.isEmpty)
        XCTAssertEqual(leftBehind(), [])
    }

    func testANameTooLongForMacOSIsCutBeforeItsExtension() async throws {
        try await save(String(repeating: "L", count: 300) + ".txt")
        try await wait { self.browser.loot.kept.count == 1 || self.browser.fetches.entries.contains { $0.state == .failed } }
        XCTAssertEqual(try names("downloads"), [String(repeating: "L", count: 236) + ".txt"])
    }

    func testNames() {
        XCTAssertEqual(Browser.shortened("Acct_Statement_XXXXXXXX9915_27122026.txt"), "Acct_Statement_XXXXXXXX9915_27122026.txt")
        let family = String(repeating: "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}", count: 60)
        let one = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}"
        XCTAssertEqual(Browser.shortened(family + ".csv"), String(repeating: one, count: 29) + ".csv", "never through a character")
        XCTAssertEqual(Browser.shortened(String(repeating: "a", count: 300)).count, 240)
    }

    func testOnlyAPagesOwnFileIsStaged() throws {
        let file = root.appendingPathComponent("downloads/a.txt")
        XCTAssertNil(Browser.staging(URL(string: "https://example.com/a.txt"), for: file))
        XCTAssertNil(Browser.staging(URL(string: "data:text/plain,a"), for: file))
        XCTAssertNil(Browser.staging(nil, for: file))
        let staged = try XCTUnwrap(Browser.staging(URL(string: "blob:https://example.com/1"), for: file))
        try FileManager.default.removeItem(at: staged.deletingLastPathComponent())
    }

    private func save(_ name: String, in other: Search.Tab? = nil) async throws {
        _ = try await (other ?? tab).web.evaluateJavaScript("""
        { const u = URL.createObjectURL(new Blob(['x'.repeat(166000)], { type: 'text/plain' }));
          const a = document.createElement('a'); a.href = u; a.download = '\(name)';
          document.body.append(a); a.click(); a.remove(); URL.revokeObjectURL(u); } 0
        """)
    }

    private func refuse(_ on: Bool) throws {
        try FileManager.default.setAttributes([.posixPermissions: on ? 0o555 : 0o755],
                                              ofItemAtPath: root.appendingPathComponent("downloads").path)
    }

    private func names(_ folder: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(folder).path).sorted()
    }

    private func leftBehind() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)) ?? [])
            .filter { $0.hasPrefix("Search-page-file-") }
    }

    private func wait(file: StaticString = #filePath, line: UInt = #line, _ met: () -> Bool) async throws {
        for _ in 0..<1500 {
            if met() { return }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTFail("timed out", file: file, line: line)
    }
}
