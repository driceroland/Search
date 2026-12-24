import AppKit
import WebKit
import XCTest
@testable import Search

/// Close the leftover tab when a link opens an app (LeftoverTabs.swift):
/// which links leave their page over, and which tabs may go.
@MainActor
final class LeftoverTabsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func tab(bench: Bool = false) -> Tab {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        return Tab(bench: bench, configuration: configuration)
    }

    func testAppLinksLeaveTheirPageOverButEmailAndPhoneLinksDont() {
        for scheme in ["zoommtg", "msteams", "slack", "figma", "x-apple.systempreferences", "ZOOMMTG"] {
            XCTAssertTrue(LeftoverTabs.leaves(scheme: scheme), scheme)
        }
        for scheme in ["mailto", "tel", "sms", "facetime", "facetime-audio", "TEL"] {
            XCTAssertFalse(LeftoverTabs.leaves(scheme: scheme), scheme)
        }
    }

    func testOnlyATabALinkOpenedGoes() {
        let mine = tab()
        XCTAssertFalse(LeftoverTabs.closes(mine), "a tab you opened yourself")
        let linked = tab()
        linked.forLink = true
        XCTAssertTrue(LeftoverTabs.closes(linked), "a link from another app, or a ⌘-click")
        let opened = tab()
        opened.opener = mine.id
        XCTAssertTrue(LeftoverTabs.closes(opened), "a tab a page's link opened")
        let pinned = tab()
        pinned.forLink = true
        pinned.pin = "Zoom"
        XCTAssertFalse(LeftoverTabs.closes(pinned), "a pin")
        let script = tab(bench: true)
        script.forLink = true
        XCTAssertFalse(LeftoverTabs.closes(script), "a script's or a coding agent's tab")
    }

    /// The page itself goes, never another; from behind, it moves nobody.
    func testThePageThatHandedItsLinkOnGoesAndNothingElse() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let was = browser.prefs.closesLeftoverTabs
        browser.prefs.closesLeftoverTabs = true
        defer {
            browser.prefs.closesLeftoverTabs = was
            browser.closeAll()
        }
        func add(from opener: Tab? = nil) -> Tab {
            let made = tab()
            made.setAddressOptimistically(URL(string: "https://page.example")!)
            _ = made.web
            made.opener = opener?.id
            browser.prepare(made)
            browser.insert(made, at: browser.tabs.count)
            return made
        }
        func handsOn(_ tab: Tab, _ scheme: String = "zoommtg") async throws {
            browser.closeLeftover(tab.web, scheme: scheme)
            try await Task.sleep(for: .milliseconds(200))
        }
        func open(_ tab: Tab) -> Bool { browser.tabs.contains { $0 === tab } }

        let invite = add(), reading = add()
        let front = add(from: invite)
        browser.select(front)
        try await handsOn(front, "tel")
        XCTAssertTrue(open(front), "a phone link's page stays")
        try await handsOn(front)
        XCTAssertFalse(open(front))
        XCTAssertEqual(browser.activeID, invite.id, "back to the page with the link")

        let behind = add(from: invite)
        browser.select(reading)
        try await handsOn(behind)
        XCTAssertFalse(open(behind))
        XCTAssertEqual(browser.activeID, reading.id, "one behind doesn't take you from what you read")

        try await handsOn(reading)
        XCTAssertTrue(open(reading), "a tab you opened yourself")
        browser.prefs.closesLeftoverTabs = false
        let off = add(from: invite)
        try await handsOn(off)
        XCTAssertTrue(open(off), "off, everything stays")
    }
}
