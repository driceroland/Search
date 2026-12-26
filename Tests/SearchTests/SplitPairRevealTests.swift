import AppKit
import XCTest
@testable import Search

@MainActor
final class SplitPairRevealTests: XCTestCase {
    func testOppositeSidesContractToTheirOwnOutsideEdgeIncludingTheGutter() throws {
        let left = CGRect(x: 0, y: 0, width: 203, height: 400)
        let right = CGRect(x: 210, y: 0, width: 390, height: 400)
        let l = try XCTUnwrap(PaneStage.PairReveal(gone: left, kept: right))
        let r = try XCTUnwrap(PaneStage.PairReveal(gone: right, kept: left))
        XCTAssertEqual(l.from, CGRect(x: 0, y: 0, width: 210, height: 400))
        XCTAssertEqual(l.to, CGRect(x: 0, y: 0, width: 0, height: 400))
        XCTAssertEqual(r.from, CGRect(x: 203, y: 0, width: 397, height: 400))
        XCTAssertEqual(r.to, CGRect(x: 600, y: 0, width: 0, height: 400))
    }

    func testStackedCardsContractVerticallyEvenWithToolbars() throws {
        let top = CGRect(x: 10, y: 29, width: 600, height: 161)
        let bottom = CGRect(x: 10, y: 225, width: 600, height: 200)
        let t = try XCTUnwrap(PaneStage.PairReveal(gone: top, kept: bottom))
        let b = try XCTUnwrap(PaneStage.PairReveal(gone: bottom, kept: top))
        XCTAssertEqual(t.from, CGRect(x: 10, y: 29, width: 600, height: 196))
        XCTAssertEqual(t.to, CGRect(x: 10, y: 29, width: 600, height: 0))
        XCTAssertEqual(b.from, CGRect(x: 10, y: 190, width: 600, height: 235))
        XCTAssertEqual(b.to, CGRect(x: 10, y: 425, width: 600, height: 0))
    }

    func testNonAdjacentOrEmptyRectsDoNotInventAMotion() {
        let whole = CGRect(x: 0, y: 0, width: 600, height: 400)
        XCTAssertNil(PaneStage.PairReveal(gone: whole, kept: whole))
        XCTAssertNil(PaneStage.PairReveal(gone: .zero, kept: whole))
        XCTAssertNil(PaneStage.PairReveal(gone: whole, kept: whole.offsetBy(dx: 607, dy: 407)))
    }
}
