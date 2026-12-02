import AppKit
import WebKit
import XCTest
@testable import Search

/// Idea 1462: Coupert calls chrome.tabs.create({pinned: true}) on checkout
/// pages, and each of its tabs became a pin of yours — in pins.json, synced,
/// back at every launch. A tab an extension pins is an ordinary tab at the
/// top of the row, read back pinned to extensions, never a saved pin.
@available(macOS 15.4, *)
@MainActor
final class ExtensionPinnedTabTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func context() async throws -> (URL, WKWebExtensionContext) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ext-pinned-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let manifest: [String: Any] = ["manifest_version": 3, "name": "Pins a tab", "version": "1", "permissions": ["tabs"]]
        try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"))
        return (folder, WKWebExtensionContext(for: try await WKWebExtension(resourceBaseURL: folder)))
    }

    func testActionTargetExcludesTheBackgroundFallback() async throws {
        _ = NSApplication.shared
        let (folder, context) = try await context()
        defer { try? FileManager.default.removeItem(at: folder) }
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        for tab in browser.tabs { tab.close() }
        let pin = Tab()
        pin.pin = "P"
        pin.restore(url: try XCTUnwrap(URL(string: "about:blank#pin")), title: "Pin")
        let privateTab = Tab(shy: true)
        let active = Tab()
        let extensions = Extensions.shared

        browser.showRow([pin, privateTab], active: privateTab.id)
        XCTAssertTrue(extensions.activeAdapter(of: browser, for: context)?.tab === pin)
        XCTAssertNil(extensions.activeAdapter(of: browser, for: context, allowingPrivateFallback: false))

        browser.activeID = nil
        XCTAssertNil(extensions.activeAdapter(of: browser, for: context))
        browser.activeID = pin.id
        XCTAssertNil(extensions.activeAdapter(of: browser, for: context, allowingPrivateFallback: false))

        browser.showRow([pin, active], active: active.id)
        XCTAssertTrue(extensions.activeAdapter(of: browser, for: context, allowingPrivateFallback: false)?.tab === active)
        XCTAssertTrue(pin.asleep)
    }

    func testAnExtensionsPinIsForThisRunOnlyAndNeverSaved() async throws {
        _ = NSApplication.shared
        let (folder, context) = try await context()
        defer { try? FileManager.default.removeItem(at: folder) }
        let browser = Browser(record: WindowRecord())
        Browsers.register(browser)
        let prefs = browser.prefs
        let groups = prefs.usesTabGroups
        prefs.usesTabGroups = false
        defer {
            for tab in browser.tabs where tab.pin != nil { browser.unpin(tab) }
            browser.closeAll()
            prefs.usesTabGroups = groups
        }
        for count in 1...4 {
            if count > 1 { browser.newTab() }
            browser.tabs.last?.restore(url: URL(string: "https://example.com/\(count)")!, title: "Tab \(count)")
        }
        let yours = browser.tabs[0]
        browser.pin(yours)
        let coupert = browser.tabs[3]
        coupert.restore(url: URL(string: "https://www.coupert.com/api/v2/out/1462")!, title: "Coupert")
        let adapter = Extensions.shared.adapter(for: coupert)
        XCTAssertFalse(adapter.isPinned(for: context))

        try await adapter.setPinned(true, for: context)
        XCTAssertNil(coupert.pin, "not a pin of yours")
        XCTAssertTrue(coupert.extensionPinned)
        XCTAssertTrue(adapter.isPinned(for: context), "pinned to the extension that asked")
        XCTAssertEqual(browser.pinnedCount, 1)
        XCTAssertEqual(browser.tabs.firstIndex { $0 === coupert }, 1, "at the top of the row, under your pins")
        let saved = Pins.defs(browser.spaceID) + Pins.shared(browser.profileID)
        XCTAssertFalse(saved.contains { $0.home.contains("coupert") }, "never in pins.json: \(saved.map(\.home))")
        XCTAssertTrue(saved.contains { $0.home.contains("example.com/1") }, "yours still is")

        // Asked again, nothing moves.
        try await adapter.setPinned(true, for: context)
        XCTAssertEqual(browser.tabs.firstIndex { $0 === coupert }, 1)

        // Unpinned by the extension: an ordinary tab, and your pin stays.
        try await adapter.setPinned(false, for: context)
        XCTAssertFalse(coupert.extensionPinned)
        XCTAssertFalse(adapter.isPinned(for: context))
        XCTAssertNotNil(yours.pin)

        // Pinned by you after an extension did: a real pin, no longer marked.
        try await adapter.setPinned(true, for: context)
        browser.pin(coupert)
        XCTAssertNotNil(coupert.pin)
        XCTAssertFalse(coupert.extensionPinned)
        XCTAssertTrue(adapter.isPinned(for: context))
    }
}
