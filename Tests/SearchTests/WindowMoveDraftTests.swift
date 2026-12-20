import WebKit
import XCTest
@testable import Search

@MainActor
final class WindowMoveDraftTests: XCTestCase {
    private var source: Browser!
    private var destination: Browser!
    private var answer: Bool?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() {
        _ = NSApplication.shared
        answer = Ask.testing
        Ask.testing = false
        source = Browser(record: WindowRecord())
        destination = Browser(record: WindowRecord(space: source.spaceID))
    }

    override func tearDown() {
        Ask.testing = answer
        source.closeAll()
        if !destination.retired {
            destination.closeAll()
        }
        source = nil
        destination = nil
    }

    // PageDraftTests covers detecting edits inside WebKit. Here we control
    // when the answers arrive, including after a window has gone away.
    private func page(shared: Bool = false, shy: Bool = false) throws -> Tab {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = shared ? Spaces.store(for: destination.spaceID) : .nonPersistent()
        let tab = Tab(shy: shy, configuration: config)
        source.insert(tab, at: source.tabs.count)
        _ = tab.web
        tab.setAddressOptimistically(try XCTUnwrap(URL(string: "about:blank#draft")))
        return tab
    }

    func testCancelKeepsTheWholeSelectionAndMoveReopensIt() throws {
        let clean = try page()
        let draft = try page()
        let original = draft.built
        let before = source.tabs.map(\.id)
        let other = destination.tabs.map(\.id)
        var answers: [(Bool) -> Void] = []
        source.moveToWindow([clean, draft], destination) { _, reply in answers.append(reply) }
        XCTAssertEqual(answers.count, 2)
        answers.last?(true)
        XCTAssertEqual(source.tabs.map(\.id), before)
        answers.first?(false)
        XCTAssertEqual(source.tabs.map(\.id), before)
        XCTAssertEqual(destination.tabs.map(\.id), other)
        XCTAssertTrue(draft.built === original)

        Ask.testing = true
        source.moveToWindow([clean, draft], destination) { tab, reply in reply(tab === draft) }
        XCTAssertTrue(destination.tabs.contains { $0 === clean })
        XCTAssertTrue(destination.tabs.contains { $0 === draft })
        XCTAssertTrue(draft.store === Spaces.store(for: destination.spaceID))
        XCTAssertFalse(draft.built === original)
    }

    func testDestinationClosedWhileThePageAnswersKeepsTheDraftHere() throws {
        let tab = try page()
        Ask.testing = true
        var answer: ((Bool) -> Void)?
        source.moveToWindow([tab], destination) { _, reply in answer = reply }
        destination.closeAll()
        try XCTUnwrap(answer)(true)
        XCTAssertTrue(source.tabs.contains { $0 === tab })
        XCTAssertNotNil(tab.built)
    }

    func testPageWithoutEditsMovesWithoutAsking() throws {
        let tab = try page()
        source.moveToWindow(tab, destination)
        XCTAssertTrue(destination.tabs.contains { $0 === tab })
    }

    func testMovingToItsOwnWindowDoesNothing() throws {
        let tab = try page()
        let before = source.tabs.map(\.id)
        source.moveToWindow([tab], source) { _, _ in XCTFail("Nothing to ask: it stays") }
        XCTAssertEqual(source.tabs.map(\.id), before)
        XCTAssertNotNil(tab.built)
    }

    func testSharedAndPrivatePagesKeepTheirDraftsWithoutAsking() throws {
        let shared = try page(shared: true)
        let shy = try page(shy: true)
        let first = shared.built, second = shy.built
        source.moveToWindow([shared, shy], destination) { _, _ in XCTFail("No page is being rebuilt") }
        XCTAssertTrue(destination.tabs.contains { $0 === shared })
        XCTAssertTrue(destination.tabs.contains { $0 === shy })
        XCTAssertTrue(shared.built === first)
        XCTAssertTrue(shy.built === second)
    }
}
