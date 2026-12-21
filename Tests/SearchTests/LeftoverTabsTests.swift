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
}
