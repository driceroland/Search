import XCTest
@testable import Search

/// Checks `WindowRoom` coalesces sub-half-point resize jitter while publishing real size changes.
@MainActor
final class WindowRoomTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
    }

    func testWindowRoomCoalescesSubHalfPointUpdates() {
        let room = WindowRoom()
        var publishCount = 0
        let cancellable = room.$size.dropFirst().sink { _ in
            publishCount += 1
        }
        defer { cancellable.cancel() }

        room.update(CGSize(width: 1200, height: 800))
        XCTAssertEqual(room.size, CGSize(width: 1200, height: 800))
        XCTAssertEqual(publishCount, 1)

        room.update(CGSize(width: 1200.3, height: 800.4))
        XCTAssertEqual(publishCount, 1)

        room.update(CGSize(width: 1700, height: 1050))
        XCTAssertEqual(room.size, CGSize(width: 1700, height: 1050))
        XCTAssertEqual(publishCount, 2)
    }
}
