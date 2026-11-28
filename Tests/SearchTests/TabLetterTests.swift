import XCTest
import SwiftUI
@testable import Search

@MainActor
final class TabLetterTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testHostAndDomain() {
        let url = URL(string: "https://mail.google.com/inbox")!
        XCTAssertEqual(TabLetter.subdomain.mark(address: url, title: "Inbox"), "M")
        XCTAssertEqual(TabLetter.domain.mark(address: url, title: "Inbox"), "G")
        XCTAssertEqual(TabLetter.title.mark(address: url, title: "Inbox"), "I")
        XCTAssertEqual(TabLetter.domain.mark(address: URL(string: "https://news.bbc.co.uk"), title: ""), "B")
        let dash = URL(string: "https://dash.cloudflare.com")
        XCTAssertEqual(TabLetter.subdomain.mark(address: dash, title: ""), "D")
        XCTAssertEqual(TabLetter.domain.mark(address: dash, title: ""), "C")
        XCTAssertEqual(TabLetter.subdomain.mark(address: URL(string: "https://www.example.com"), title: ""), "E")
        XCTAssertEqual(TabLetter.subdomain.mark(address: URL(string: "https://mywww.example.com"), title: ""), "M")
    }

    func testEmojiAndFallbacks() {
        let url = URL(string: "https://mail.google.com")!
        XCTAssertEqual(TabLetter.title.mark(address: url, title: "  \u{1F469}\u{200D}\u{1F4BB} Work"), "\u{1F469}\u{200D}\u{1F4BB}")
        XCTAssertEqual(TabLetter.title.mark(address: url, title: " \n"), "M")
        XCTAssertEqual(TabLetter.title.mark(address: url, title: "(3) Inbox"), "I")
        XCTAssertEqual(TabLetter.title.mark(address: url, title: "[12] \u{2014} Board"), "B")
        XCTAssertEqual(TabLetter.title.mark(address: url, title: "2048"), "2")
        XCTAssertEqual(TabLetter.title.mark(address: url, title: "\u{2764}\u{FE0F} Saved"), "\u{2764}\u{FE0F}")
        XCTAssertEqual(TabLetter.title.mark(address: url, title: "\u{00DF}trasse"), "\u{00DF}")
        XCTAssertEqual(TabLetter.title.mark(address: url, title: "(...)"), "M")
        for choice in TabLetter.allCases {
            XCTAssertEqual(choice.mark(address: URL(fileURLWithPath: "/tmp/report.txt"), title: ""), "R")
            XCTAssertEqual(choice.mark(address: URL(string: "http://localhost:8080"), title: ""), "L")
            XCTAssertEqual(choice.mark(address: URL(string: "http://127.0.0.1"), title: ""), "1")
            XCTAssertEqual(choice.mark(address: nil, title: ""), "\u{2022}")
        }
    }

    func testTabUsesTheSavedChoiceImmediately() {
        let prefs = Shared.prefs
        let saved = Store.settings.object(forKey: "tabs.letter")
        let choice = prefs.tabLetter
        defer {
            prefs.tabLetter = choice
            Store.settings.set(saved, forKey: "tabs.letter")
        }
        let tab = Tab()
        tab.restore(url: URL(string: "https://mail.google.com/inbox")!, title: "Inbox")
        for (source, expected) in [(TabLetter.subdomain, "M"), (.domain, "G"), (.title, "I")] {
            prefs.tabLetter = source
            XCTAssertEqual(tab.monogram, expected)
            XCTAssertEqual(Preferences().tabLetter, source)
        }
        tab.name = "Work"
        XCTAssertEqual(tab.monogram, "W")
        Store.settings.set("domain", forKey: "tabs.letter")
        prefs.reread()
        XCTAssertEqual(tab.monogram, "G")
        let outgoing = SyncSettings.items(prefs)
        prefs.tabLetter = .title
        SyncSettings.apply(outgoing, to: prefs)
        XCTAssertEqual(prefs.tabLetter, .domain)
        SyncSettings.apply(["set:tabs.letter": "\"future-value\""], to: prefs)
        XCTAssertEqual(prefs.tabLetter, .domain)
        Store.settings.set("future-value", forKey: "tabs.letter")
        XCTAssertEqual(Preferences().tabLetter, .subdomain)
        Store.settings.removeObject(forKey: "tabs.letter")
        XCTAssertEqual(Preferences().tabLetter, .subdomain)
    }

    func testSettingAndUpdateCardOnlyOfferLetters() throws {
        let prefs = Preferences()
        let saved = Store.settings.object(forKey: "glyph")
        defer { Store.settings.set(saved, forKey: "glyph") }
        let item = try XCTUnwrap(SettingsIndex.item("tabs.letter"))
        let release = try XCTUnwrap(WhatsNew.releases.first)
        XCTAssertTrue(release.settings.contains(item.id))
        XCTAssertEqual(item.parent, "glyph")
        var heights: [Glyph: CGFloat] = [:]
        for glyph in Glyph.allCases {
            prefs.glyph = glyph
            XCTAssertEqual(SettingsIndex.applies(item, prefs), glyph == .letters)
            let host = NSHostingView(rootView: WhatsNewCard(release: release, close: {}, settings: {}, optInForced: false, prefs: prefs))
            host.frame = NSRect(origin: .zero, size: host.fittingSize)
            host.layoutSubtreeIfNeeded()
            heights[glyph] = host.fittingSize.height
        }
        XCTAssertGreaterThan(try XCTUnwrap(heights[.letters]), try XCTUnwrap(heights[.icons]) + 30)
    }
}
