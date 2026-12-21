import XCTest
@testable import Search

/// A page's file chooser is answered exactly once: WebKit ends Search when
/// its reply is let go unanswered, or called twice.
@MainActor
final class FileChoiceTests: XCTestCase {
    func testLetGoUnansweredAnswersCancelled() {
        var answers: [[URL]?] = []
        var choice: FileChoice? = FileChoice { answers.append($0) }
        // As AppKit does when it drops a sheet's completion without calling it.
        var finish: (([URL]?) -> Void)? = choice!.answer
        choice = nil
        XCTAssertTrue(answers.isEmpty)
        finish = nil
        XCTAssertNil(finish)
        XCTAssertEqual(answers.count, 1)
        XCTAssertNil(answers[0] as [URL]?)
    }

    func testAnsweredOnceOnly() {
        var answers: [[URL]?] = []
        let file = URL(fileURLWithPath: "/tmp/a.txt")
        do {
            let answer = FileChoice { answers.append($0) }.answer
            answer([file])
            answer(nil)
        }
        XCTAssertEqual(answers.count, 1)
        XCTAssertEqual(answers[0], [file])
    }
}
