import XCTest
@testable import Search

/// "can't prove who it is" is asked once for all the connections a page
/// opens at once to its site, not once more after each answer (#2054).
@MainActor
final class TrustAnswersTests: XCTestCase {
    private let answers = TrustAnswers()

    func testConnectionsWaitingTakeTheOneAnswer() {
        var got: [Bool] = []
        XCTAssertTrue(answers.join("www.youtube.com|aa") { got.append($0) })
        XCTAssertFalse(answers.join("www.youtube.com|aa") { got.append($0) })
        XCTAssertFalse(answers.join("www.youtube.com|aa") { got.append($0) })
        XCTAssertEqual(got, [])
        answers.answer("www.youtube.com|aa", ok: false)
        XCTAssertEqual(got, [false, false, false])
    }

    func testGoBackStandsAMomentForTheWholeSiteThenAsksAgain() {
        let now = Date()
        var got: [Bool] = []
        XCTAssertTrue(answers.join("a.example|1", now: now) { got.append($0) })
        XCTAssertTrue(answers.join("a.example|2", now: now) { got.append($0) })
        answers.answer("a.example|1", ok: false, now: now)
        // The site's other certificate waiting is refused with it.
        XCTAssertEqual(got, [false, false])
        // One coming just after takes the no without a question.
        XCTAssertFalse(answers.join("a.example|3", now: now.addingTimeInterval(1)) { got.append($0) })
        XCTAssertEqual(got, [false, false, false])
        // Another site still asks.
        XCTAssertTrue(answers.join("b.example|1", now: now.addingTimeInterval(1)) { _ in })
        // Later, a load you start yourself asks again.
        XCTAssertTrue(answers.join("a.example|1", now: now.addingTimeInterval(TrustAnswers.lingers + 1)) { _ in })
    }

    func testContinueAnywayIsForTheCertificateShownOnly() {
        let now = Date()
        var got: [String: Bool] = [:]
        XCTAssertTrue(answers.join("a.example|1", now: now) { got["first"] = $0 })
        XCTAssertFalse(answers.join("a.example|1", now: now) { got["same"] = $0 })
        XCTAssertTrue(answers.join("a.example|2", now: now) { got["other"] = $0 })
        answers.answer("a.example|1", ok: true, now: now)
        XCTAssertEqual(got, ["first": true, "same": true])
        // Another certificate on the same name is still asked about.
        XCTAssertTrue(answers.join("a.example|3", now: now) { _ in })
        XCTAssertFalse(answers.join("a.example|1", now: now.addingTimeInterval(1)) { got["after"] = $0 })
        XCTAssertEqual(got["after"], true)
    }
}
