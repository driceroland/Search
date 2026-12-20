import AppKit
import WebKit
import XCTest
@testable import Search

@MainActor
final class DuplicateTabHistoryTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testDuplicateKeepsBothDirectionsWithoutMovingTheSource() async throws {
        try await checkDuplicate(privateTab: false)
    }

    func testPrivateDuplicateKeepsHistoryInItsPrivateStore() async throws {
        try await checkDuplicate(privateTab: true)
    }

    func testDuplicateFromTabMenuKeepsSleepingTabsHistory() async throws {
        try await checkDuplicate(privateTab: false, sleepSource: true)
    }

    private func checkDuplicate(privateTab: Bool, sleepSource: Bool = false) async throws {
        _ = NSApplication.shared
        let server = try LocalPageServer([
            "/a": .init(type: "text/html", body: "<!doctype html><title>A</title>First page"),
            "/b": .init(type: "text/html", body: "<!doctype html><title>B</title>Middle page"),
            "/c": .init(type: "text/html", body: "<!doctype html><title>C</title>Last page"),
        ])
        defer { server.stop() }
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 800, height: 600),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }

        let a = server.url("/a"), b = server.url("/b"), c = server.url("/c")
        let seed = privateTab ? Search.Tab(shy: true) : nil
        let source = browser.open(a, foreground: true, from: seed)
        window.contentView = source.web
        try await waitFor(a, in: source)
        source.go(to: b)
        try await waitFor(b, in: source)
        source.go(to: c)
        try await waitFor(c, in: source)
        source.back()
        try await waitFor(b, in: source)
        XCTAssertEqual(source.pages(back: true).map(\.url), [a])
        XCTAssertEqual(source.pages(back: false).map(\.url), [c])

        if sleepSource {
            browser.newTab()
            source.sleep(picture: nil)
            XCTAssertTrue(source.asleep)
            browser.duplicate(source)
        } else {
            browser.duplicate()
        }
        let duplicate = try XCTUnwrap(browser.active)
        XCTAssertFalse(duplicate === source)
        XCTAssertEqual(duplicate.shy, privateTab)
        if privateTab {
            XCTAssertFalse(duplicate.store.isPersistent)
            XCTAssertTrue(duplicate.store === source.store)
        }
        window.contentView = duplicate.web
        try await waitFor(b, in: duplicate)
        let back = duplicate.pages(back: true).map(\.url)
        let forward = duplicate.pages(back: false).map(\.url)
        XCTAssertEqual(back, [a])
        XCTAssertEqual(forward, [c])
        guard back == [a], forward == [c] else {
            return
        }

        duplicate.forward()
        try await waitFor(c, in: duplicate)
        duplicate.back()
        try await waitFor(b, in: duplicate)
        duplicate.back()
        try await waitFor(a, in: duplicate)
        XCTAssertEqual(source.address, b)
        if !sleepSource {
            XCTAssertEqual(source.committed, b)
            XCTAssertEqual(source.pages(back: true).map(\.url), [a])
            XCTAssertEqual(source.pages(back: false).map(\.url), [c])
        }
    }

    private func waitFor(
        _ url: URL,
        in tab: Search.Tab,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        for _ in 0..<200 {
            if tab.committed == url, !tab.web.isLoading {
                return
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertEqual(tab.committed, url, file: file, line: line)
        XCTAssertFalse(tab.web.isLoading, file: file, line: line)
    }
}
