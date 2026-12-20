import AppKit
import XCTest
@testable import Search

/// A browser's live view passes a constraints update SwiftUI asks for in its
/// own layout on at the next turn: on macOS 15, in SwiftUI's window, asked
/// at once each animation frame, it ran the window over AppKit's "Update
/// Constraints in Window" limit once the last tab closed (crash report,
/// 1.0.25); past the first few in one turn, asked again by each pass, as tabs
/// opened, changed or had their address typed in (#2139). Nothing reaches
/// the screen.
@MainActor
final class BrowserViewConstraintsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func view() throws -> BrowserView {
        let slot = WindowSlot(Browser(record: WindowRecord()))
        let view = try XCTUnwrap(slot.shown.first)
        view.updateConstraintsForSubtreeIfNeeded()
        return view
    }

    private func nextTurn() {
        let done = expectation(description: "one turn")
        DispatchQueue.main.async { done.fulfill() }
        wait(for: [done], timeout: 2)
    }

    func testOutsideLayoutItIsMarkedAtOnce() throws {
        let view = try view()
        view.needsUpdateConstraints = false
        view.needsUpdateConstraints = true
        XCTAssertTrue(view.needsUpdateConstraints)
    }

    func testInsideLayoutItWaitsForTheNextTurn() throws {
        let view = try view()
        view.needsUpdateConstraints = false
        view.duringLayout {
            view.needsUpdateConstraints = true
            view.needsUpdateConstraints = true
        }
        XCTAssertFalse(view.needsUpdateConstraints)
        nextTurn()
        XCTAssertTrue(view.needsUpdateConstraints)
    }

    func testPastTheFirstFewInATurnTheRestWaitForTheNextTurn() throws {
        let view = try view()
        nextTurn()
        // The turn's first few, each asked again after a pass, at once.
        for _ in 0..<BrowserView.marksPerTurn {
            view.needsUpdateConstraints = true
            XCTAssertTrue(view.needsUpdateConstraints)
            view.updateConstraintsForSubtreeIfNeeded()
        }
        XCTAssertFalse(view.needsUpdateConstraints)
        // One more in the same turn: a loop, passed on at the next turn.
        view.needsUpdateConstraints = true
        XCTAssertFalse(view.needsUpdateConstraints)
        nextTurn()
        XCTAssertTrue(view.needsUpdateConstraints)
        // A fresh turn passes them on at once again.
        view.updateConstraintsForSubtreeIfNeeded()
        nextTurn()
        view.needsUpdateConstraints = true
        XCTAssertTrue(view.needsUpdateConstraints)
    }
}
