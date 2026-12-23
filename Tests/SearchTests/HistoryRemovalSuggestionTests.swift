import AppKit
import XCTest
@testable import Search

@MainActor
final class HistoryRemovalSuggestionTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testRemovingLastPageAlsoRemovesTheHiddenHomeFromTheFieldAndDisk() throws {
        let file = "remove-home-\(UUID()).json"
        let history = History(file: file)
        defer { history.retire() }
        history.settleLoad()
        let page = try XCTUnwrap(URL(string: "https://glacier-notes.example/walk?day=1#map"))
        history.record(page, title: "Walking notes")
        let typed = "glacier-not"
        let matches = history.suggestions(for: typed)
        XCTAssertNotNil(history.completion(for: typed, among: matches))
        XCTAssertEqual(history.everything().count, 1)
        history.forget(try XCTUnwrap(history.everything().first).key)
        XCTAssertTrue(history.everything().isEmpty)
        XCTAssertTrue(history.suggestions(for: typed).isEmpty)
        XCTAssertNil(history.completion(for: typed, among: history.suggestions(for: typed)))
        history.flush()
        let restored = History(file: file)
        defer { restored.retire() }
        restored.settleLoad()
        XCTAssertTrue(restored.suggestions(for: typed).isEmpty)
    }

    func testRemovingASelectionKeepsOtherPagesAndExplicitHomeVisits() throws {
        let history = History(file: "remove-selection-\(UUID()).json")
        defer { history.retire() }
        history.settleLoad()
        let root = "https://glacier-notes.example"
        let one = URL(string: root + "/one")!
        let two = URL(string: root + "/two")!
        let home = URL(string: root + "/")!
        let other = URL(string: "https://coastal-walk.example/")!
        let trip = other.appendingPathComponent("trip")
        for page in [one, two, other, trip] { history.record(page, title: "Walk") }
        history.forget(History.identity(for: one))
        let kept = history.suggestions(for: "glacier-not").map(\.url)
        XCTAssertTrue(kept.contains(home))
        XCTAssertTrue(kept.contains(two))
        XCTAssertFalse(kept.contains(one))
        history.forget(keys: Set([two, trip].map(History.identity(for:))))
        XCTAssertTrue(history.suggestions(for: "glacier-not").isEmpty)
        XCTAssertEqual(history.suggestions(for: "coastal-walk").map(\.url), [other])
    }

    func testAnEarlyRemovalDoesNotDeleteAHomeStillOnDisk() throws {
        let file = "saved-home-\(UUID()).json"
        let writer = History(file: file)
        defer { writer.retire() }
        writer.settleLoad()
        let home = URL(string: "https://glacier-notes.example/")!
        writer.record(home, title: "Glacier Notes")
        writer.flush()
        let reader = History(file: file)
        defer { reader.retire() }
        let page = home.appendingPathComponent("trip")
        reader.record(page, title: "Trip")
        reader.forget(History.identity(for: page))
        reader.settleLoad()
        XCTAssertEqual(reader.everything().map(\.url), [home])
        XCTAssertEqual(reader.suggestions(for: "glacier-not").map(\.url), [home])
    }

    func testOriginsAreIndependentWhenDeletingBeforeLoadingFinishes() throws {
        let file = "remove-during-load-\(UUID()).json"
        let writer = History(file: file)
        defer { writer.retire() }
        writer.settleLoad()
        let urls = ["http://www.glacier-notes.example:8080/one",
                    "http://www.glacier-notes.example:8080/two",
                    "https://glacier-notes.example/three"].map { URL(string: $0)! }
        for page in urls { writer.record(page, title: "Walk") }
        writer.flush()
        let reader = History(file: file)
        defer { reader.retire() }
        reader.forget(keys: Set(urls.prefix(2).map(History.identity(for:))))
        reader.settleLoad()
        let kept = reader.suggestions(for: "glacier-not").map(\.url)
        XCTAssertEqual(Set(kept), [urls[2], URL(string: "https://glacier-notes.example/")!])
    }

    /// An icon imported from another browser, or kept from before icons
    /// were per page, stands for the whole site at its "/". Taking the
    /// hidden home along must not take that icon, which bookmarks wear.
    func testTheHiddenHomeGoesButTheSitesIconStays() async throws {
        _ = NSApplication.shared
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 16,
                                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                 isPlanar: false, colorSpaceName: .deviceRGB,
                                                 bytesPerRow: 0, bitsPerPixel: 0))
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let host = "icon-kept-\(UUID().uuidString.prefix(8).lowercased()).example"
        await Favicons.shared.adopt(png, for: host)
        XCTAssertNotNil(Favicons.shared.cached(host))
        let history = History(file: "remove-home-icon-\(UUID()).json")
        defer { history.retire() }
        history.settleLoad()
        let page = try XCTUnwrap(URL(string: "https://\(host)/trip"))
        history.record(page, title: "Trip")
        history.forget(History.identity(for: page))
        XCTAssertTrue(history.suggestions(for: String(host.prefix(12))).isEmpty, "the hidden home went")
        XCTAssertNotNil(Favicons.shared.cached(host), "the site's own icon stays")
    }
}
