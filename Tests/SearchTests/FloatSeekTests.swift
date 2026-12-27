import JavaScriptCore
import XCTest
@testable import Search

/// The line along the bottom of the floating video, dragged to seek (#2848).
@MainActor final class FloatSeekTests: XCTestCase {
    func testAlongTheLineSeeksAndAcrossItResizes() {
        // On the line, the bottom edge's handle: which it is comes with the drag.
        let bounds = NSRect(x: 0, y: 0, width: 440, height: 247)
        XCTAssertEqual(Float.resizeHandle(at: NSPoint(x: 220, y: 1), in: bounds), .bottom)
        XCTAssertNil(Float.seeks(CGVector(dx: 0, dy: 0)))
        XCTAssertNil(Float.seeks(CGVector(dx: 2, dy: -2)))
        XCTAssertEqual(Float.seeks(CGVector(dx: 4, dy: 1)), true)
        XCTAssertEqual(Float.seeks(CGVector(dx: -40, dy: 12)), true)
        XCTAssertEqual(Float.seeks(CGVector(dx: 1, dy: -4)), false)
        XCTAssertEqual(Float.seeks(CGVector(dx: 0, dy: 30)), false)
    }

    /// The page's own scripts, on a video made up here.
    func testThePageSaysHowLongItIsAndGoesWhereItIsTold() throws {
        let page = try XCTUnwrap(JSContext())
        page.exceptionHandler = { _, error in XCTFail(error?.toString() ?? "JavaScript error") }
        page.evaluateScript("""
        var video = { currentTime: 15, duration: 60, paused: false };
        var document = { querySelector: function () { return video; } };
        """)
        func now() throws -> [Double] {
            try XCTUnwrap(page.evaluateScript(Isolate.controls(skipAdHosts: []))?.toArray() as? [NSNumber]).map(\.doubleValue)
        }
        XCTAssertEqual(try now(), [0.25, 1, 0, 60])
        page.evaluateScript(Isolate.seek(to: 42))
        XCTAssertEqual(try now(), [0.7, 1, 0, 60])
        // A live stream has no end, and so nowhere to drag the line to.
        page.evaluateScript("video.duration = Infinity")
        XCTAssertEqual(try now(), [0, 1, 0, 0])
    }
}
