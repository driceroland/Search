import XCTest
@testable import Search

/// A peek in front is its window's tab in front to extensions (idea 1521),
/// but a private one stays out of sight of an extension not let into
/// private tabs: it isn't told its tab in front changed when one opens or
/// closes.
@available(macOS 15.4, *)
final class ExtensionPeekPrivacyTests: XCTestCase {
    func testAPrivatePeekIsNoNewsToAnExtensionKeptOutOfPrivateTabs() {
        XCTAssertFalse(Extensions.hearsPeek(now: true, was: nil, mayGoPrivate: false), "opened")
        XCTAssertFalse(Extensions.hearsPeek(now: nil, was: true, mayGoPrivate: false), "closed or hidden")
        XCTAssertTrue(Extensions.hearsPeek(now: true, was: nil, mayGoPrivate: true), "one let in hears it")
    }

    func testAnOrdinaryPeekIsNewsToEvery() {
        XCTAssertTrue(Extensions.hearsPeek(now: false, was: nil, mayGoPrivate: false))
        XCTAssertTrue(Extensions.hearsPeek(now: nil, was: false, mayGoPrivate: false))
        // From a private peek straight to an ordinary one: the new one is news.
        XCTAssertTrue(Extensions.hearsPeek(now: false, was: true, mayGoPrivate: false))
        XCTAssertFalse(Extensions.hearsPeek(now: nil, was: nil, mayGoPrivate: true))
    }
}
