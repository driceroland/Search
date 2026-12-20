import XCTest
@testable import DevToolsFull

/// A source map is whatever a page serves, so one written to hurt must be
/// refused, not trusted with the arithmetic. Each of these stopped the app
/// with an overflow trap before positions were limited to 32 bits.
final class SourceMapHostileTests: XCTestCase {
    /// A VLQ for `value`, as a map's mappings write one.
    private func vlq(_ value: Int) -> String {
        let digits = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/")
        var rest = value < 0 ? ((-value) << 1) | 1 : value << 1
        var out = ""
        repeat {
            var digit = rest & 31
            rest >>= 5
            if rest > 0 {
                digit |= 32
            }
            out.append(digits[digit])
        } while rest > 0
        return out
    }

    private func map(_ mappings: String, offsetLine: Int? = nil) -> String {
        let inner = #"{"version":3,"sources":["a.js"],"names":[],"mappings":"\#(mappings)"}"#
        guard let offsetLine else {
            return inner
        }
        return #"{"version":3,"sections":[{"offset":{"line":\#(offsetLine),"column":0},"map":\#(inner)}]}"#
    }

    func testColumnsThatAddUpPastIntAreRefused() {
        // 2^58 a segment, 64 segments on one line: their sum is past Int.max.
        let huge = vlq(1 << 58)
        let mappings = Array(repeating: huge, count: 64).joined(separator: ",")
        XCTAssertThrowsError(try DeveloperSourceMap(text: map(mappings), mapURL: nil, scriptURL: nil))
    }

    func testOriginalLinesThatAddUpPastIntAreRefused() {
        let huge = vlq(1 << 58)
        let mappings = Array(repeating: "A" + "A" + huge + "A", count: 64).joined(separator: ",")
        XCTAssertThrowsError(try DeveloperSourceMap(text: map(mappings), mapURL: nil, scriptURL: nil))
    }

    func testASectionOffsetPastIntIsRefused() {
        XCTAssertThrowsError(try DeveloperSourceMap(
            text: map("AAAA", offsetLine: Int.max),
            mapURL: nil,
            scriptURL: nil
        ))
        XCTAssertThrowsError(try DeveloperSourceMap(text: map("AAAA", offsetLine: -1), mapURL: nil, scriptURL: nil))
    }

    func testAnOrdinaryMapStillReads() throws {
        let map = try DeveloperSourceMap(text: map("AAAA,CAAC;AACA", offsetLine: 3), mapURL: nil, scriptURL: nil)
        XCTAssertEqual(map.mappings.map(\.generatedLine), [3, 3, 4])
        XCTAssertEqual(map.mappings.map(\.generatedColumn), [0, 1, 0])
    }
}
