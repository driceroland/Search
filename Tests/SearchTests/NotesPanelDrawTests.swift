import AppKit
import SwiftUI
import XCTest
@testable import Search

/// The Notes page (StickyNotesPage.swift) drawn, for a look: written to
/// NOTES_PANEL_PICTURE when that is set, and drawn without failing always.
@MainActor
final class NotesPanelDrawTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testTheListDraws() throws {
        let browser = Browser()
        browser.prefs.stickyNotes = true
        let notes = browser.stickyNotes
        let now = Date()
        notes.set(.site, for: URL(string: "https://www.example.com/a")!, title: "Example", text: "Use the work account here.", at: now)
        notes.set(.page, for: URL(string: "https://shop.example.org/renew")!, title: "Renew your plan",
                  text: "Call before the 14th.\nAsk about the loyalty discount.\nThird line not shown.", at: now.addingTimeInterval(-60))
        notes.set(.page, for: URL(string: "https://news.site.net/story")!, title: "", text: "Read the follow-up.",
                  at: now.addingTimeInterval(-86_400 * 2))
        defer { notes.deleteAll() }
        let host = NSHostingView(rootView: NotesPanel(browser: browser).environment(\.asTab, true).frame(width: 640, height: 560))
        host.frame = NSRect(x: 0, y: 0, width: 640, height: 560)
        host.layoutSubtreeIfNeeded()
        let picture = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: picture)
        if let path = ProcessInfo.processInfo.environment["NOTES_PANEL_PICTURE"] {
            try picture.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
        XCTAssertGreaterThan(picture.pixelsWide, 0)
    }
}
