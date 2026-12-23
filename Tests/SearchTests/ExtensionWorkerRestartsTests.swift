import XCTest
@testable import Search

/// An extension whose worker died or won't start is taken up afresh: a
/// request that comes too soon waits for its turn instead of being dropped
/// (#2592: 1Password stayed dead until Search quit), turns spread further
/// apart, it stops after `limit` in a row, and a worker that stayed up
/// starts the count again.
final class ExtensionWorkerRestartsTests: XCTestCase {
    private let t0 = Date(timeIntervalSinceReferenceDate: 1_000_000)
    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    func testFirstRequestStartsAtOnce() {
        var state = ExtensionWorkerRestarts()
        XCTAssertEqual(state.ask(at: t0), .now)
        XCTAssertEqual(state.attempts, 1)
    }

    func testRequestInsideTheMinuteWaitsForItsTurnOnce() {
        var state = ExtensionWorkerRestarts()
        XCTAssertEqual(state.ask(at: t0), .now)
        XCTAssertEqual(state.ask(at: at(10)), .later(at(60)))
        // Asked again meanwhile: the turn already handed out stands.
        XCTAssertEqual(state.ask(at: at(20)), .waiting)
        XCTAssertEqual(state.ask(at: at(59)), .waiting)
        XCTAssertTrue(state.isPending(at(60)))
        // The turn comes.
        XCTAssertEqual(state.ask(at: at(61)), .now)
        XCTAssertEqual(state.attempts, 2)
        XCTAssertFalse(state.isPending(at(60)))
    }

    func testTurnsSpreadOutAndStopAtTheLimit() {
        XCTAssertEqual(ExtensionWorkerRestarts.wait(after: 0), 0)
        XCTAssertEqual(ExtensionWorkerRestarts.wait(after: 1), 60)
        XCTAssertEqual(ExtensionWorkerRestarts.wait(after: 2), 120)
        XCTAssertEqual(ExtensionWorkerRestarts.wait(after: 3), 240)
        XCTAssertEqual(ExtensionWorkerRestarts.wait(after: 4), 480)
        XCTAssertEqual(ExtensionWorkerRestarts.wait(after: 9), ExtensionWorkerRestarts.longest)
        XCTAssertEqual(ExtensionWorkerRestarts.wait(after: 1000), ExtensionWorkerRestarts.longest)

        var state = ExtensionWorkerRestarts()
        var now = t0
        var starts: [TimeInterval] = []
        // A worker that never starts: every failure asks again at once.
        for _ in 0..<40 {
            switch state.ask(at: now) {
            case .now: starts.append(now.timeIntervalSince(t0))
            case .later(let turn): now = turn
            case .waiting: XCTFail("a turn was never taken up")
            case .giveUp, .stopped: break
            }
            if state.gaveUp { break }
        }
        XCTAssertEqual(starts, [0, 60, 180, 420, 900])
        XCTAssertEqual(state.attempts, ExtensionWorkerRestarts.limit)
        // Said once, then quiet: no loop.
        XCTAssertEqual(state.ask(at: now.addingTimeInterval(3600)), .stopped)
        XCTAssertEqual(state.ask(at: now.addingTimeInterval(7200)), .stopped)
    }

    func testReachingTheLimitIsSaidOnce() {
        var state = ExtensionWorkerRestarts()
        var now = t0
        while state.attempts < ExtensionWorkerRestarts.limit {
            if case .later(let turn) = state.ask(at: now) { now = turn }
        }
        let after = now.addingTimeInterval(ExtensionWorkerRestarts.longest + 1)
        XCTAssertEqual(state.ask(at: after), .giveUp)
        XCTAssertEqual(state.ask(at: after.addingTimeInterval(1)), .stopped)
    }

    func testStartingOnItsOwnCancelsTheWaitingTurn() {
        var state = ExtensionWorkerRestarts()
        XCTAssertEqual(state.ask(at: t0), .now)
        XCTAssertEqual(state.ask(at: at(5)), .later(at(60)))
        state.started(at: at(30))
        XCTAssertFalse(state.isPending(at(60)))
        // Still counted: it came back less than `healthy` after a restart.
        XCTAssertEqual(state.attempts, 1)
        // And the minute between fresh starts still holds.
        XCTAssertEqual(state.ask(at: at(40)), .later(at(60)))
    }

    func testAWorkerThatStaysUpStartsTheCountAgain() {
        var state = ExtensionWorkerRestarts()
        var now = t0
        while state.attempts < 4 {
            if case .later(let turn) = state.ask(at: now) { now = turn }
        }
        let last = now
        // Found running soon after that restart: still counted.
        state.started(at: last.addingTimeInterval(20))
        XCTAssertEqual(state.attempts, 4)
        // Found running ten minutes after it: a clean slate.
        state.started(at: last.addingTimeInterval(ExtensionWorkerRestarts.healthy))
        XCTAssertEqual(state.attempts, 0)
        XCTAssertEqual(state.ask(at: last.addingTimeInterval(11 * 60)), .now)
        XCTAssertEqual(state.attempts, 1)
    }

    func testAWorkerThatDiesSoonAfterEachRestartIsStillCounted() {
        // Overnight in #2592: up for a moment after each restart, then gone.
        var state = ExtensionWorkerRestarts()
        var now = t0
        var starts = 0
        for _ in 0..<60 {
            switch state.ask(at: now) {
            case .now:
                starts += 1
                state.started(at: now.addingTimeInterval(15))
                now = now.addingTimeInterval(45)
            case .later(let turn): now = turn
            case .waiting, .giveUp, .stopped: now = now.addingTimeInterval(60)
            }
        }
        XCTAssertEqual(starts, ExtensionWorkerRestarts.limit)
        XCTAssertTrue(state.gaveUp)
    }

    func testGivingUpHoldsUntilALoadEvenAfterALateStart() {
        // A start reported long after giving up (the follow-up check, or a
        // page waking the worker) doesn't begin a new round: only a reload,
        // switching it off and on, or relaunching does (a fresh state).
        var state = ExtensionWorkerRestarts()
        var now = t0
        while !state.gaveUp {
            if case .later(let turn) = state.ask(at: now) { now = turn } else { now = now.addingTimeInterval(1) }
        }
        state.started(at: now.addingTimeInterval(ExtensionWorkerRestarts.healthy))
        state.started(at: now.addingTimeInterval(24 * 3600))
        XCTAssertTrue(state.gaveUp)
        XCTAssertEqual(state.attempts, ExtensionWorkerRestarts.limit)
        XCTAssertEqual(state.ask(at: now.addingTimeInterval(24 * 3600 + 1)), .stopped)
        var reloaded = ExtensionWorkerRestarts()
        XCTAssertEqual(reloaded.ask(at: now), .now)
    }

    func testNeverTwoFreshStartsWithinTheSpacingEvenAfterAClearSlate() {
        var state = ExtensionWorkerRestarts()
        XCTAssertEqual(state.ask(at: t0), .now)
        state.started(at: at(ExtensionWorkerRestarts.healthy))
        XCTAssertEqual(state.attempts, 0)
        XCTAssertEqual(state.ask(at: at(ExtensionWorkerRestarts.healthy + 1)), .now)
        XCTAssertEqual(state.ask(at: at(ExtensionWorkerRestarts.healthy + 2)), .later(at(ExtensionWorkerRestarts.healthy + 61)))
    }
}
