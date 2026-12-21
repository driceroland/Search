import AppKit
import Combine
import XCTest
@testable import Search

@MainActor
final class TabEditObserverTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testReplacingTheFieldKeepsBothObserversUntilTheBrowserGoesAway() async throws {
        weak var offers: AnyCancellable?
        weak var card: AnyCancellable?
        weak var owner: Browser?
        try autoreleasepool {
            let browser = Browser(record: WindowRecord())
            defer { browser.closeAll() }
            owner = browser
            let field = NSView()
            TabOffersPanel.follow(browser, anchor: field)
            SiteCardPanel.follow(browser, anchor: field)
            offers = try XCTUnwrap(browser.tabOffersWatch)
            card = try XCTUnwrap(browser.siteCardWatch)

            let replacement = NSView()
            TabOffersPanel.follow(browser, anchor: replacement)
            SiteCardPanel.follow(browser, anchor: replacement)
            XCTAssertTrue(offers === browser.tabOffersWatch)
            XCTAssertTrue(card === browser.siteCardWatch)
        }
        // Let any work already queued for the browser run.
        for _ in 0..<50 where owner != nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertNil(owner)
        XCTAssertNil(offers)
        XCTAssertNil(card)
    }
}
