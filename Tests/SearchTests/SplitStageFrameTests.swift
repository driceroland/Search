import XCTest
@testable import Search

/// One page ahead of a space swipe: reuse the only known frame so the blank
/// wall is not undrawn for a run-loop turn (page flicker on land).
final class SplitStageFrameTests: XCTestCase {
    func testASinglePageKeepsItsFrameWhileTheTabAheadChanges() {
        let old = UUID(), ahead = UUID()
        let known = CGRect(x: 0, y: 0, width: 800, height: 600)
        let frames = [old: known]
        XCTAssertNil(frames[ahead], "the stage has not reported the new tab yet")
        XCTAssertEqual(
            SplitStage.frame(for: ahead, in: frames, shown: 1),
            known,
            "one page: the place already known is the same place"
        )
        XCTAssertNil(
            SplitStage.frame(for: ahead, in: frames, shown: 2),
            "two pages: don't invent a frame for the wrong pane"
        )
        XCTAssertNil(SplitStage.frame(for: ahead, in: [:], shown: 1), "nothing known yet")
        XCTAssertEqual(SplitStage.frame(for: old, in: frames, shown: 1), known)
    }
}
