import WebKit
import XCTest
@testable import Search

/// What Search tells sites it is: the Safari its WebKit belongs to, not the
/// one installed. Safari 27 on macOS 26 has an engine of its own, which no
/// other app gets, and Google Sheets sent Search what only that one can run
/// (#2366).
final class SafariVersionTests: XCTestCase {
    private func os(_ major: Int, _ minor: Int) -> OperatingSystemVersion {
        OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0)
    }

    private func version(_ installed: String?, _ build: String?, webKit: String?, _ major: Int, _ minor: Int) -> String {
        Web.safariVersion(installed: installed, build: build, webKit: webKit, os: os(major, minor))
    }

    func testSafariOnTheMacsOwnWebKitIsBelieved() {
        XCTAssertEqual(version("26.5", "21624.2.5.11.4", webKit: "21624.2.5.11.4", 26, 5), "26.5")
        XCTAssertEqual(version("26.5", "21624.2.5.11.4", webKit: "21624.2.5.11.8", 26, 5), "26.5", "one release, built apart")
        XCTAssertEqual(version("26.4", "21624.1.2", webKit: "21624.2.5", 26, 5), "26.4", "a Safari behind the engine claims no more than it can do")
    }

    func testANewerSafariOnAnOlderMacOSIsNot() {
        // This was macOS 26.7.4 with Safari 27.3.
        XCTAssertEqual(version("27.3", "21626.1.17.18.2", webKit: "21624.5.1.11.3", 26, 7), "26.6")
        XCTAssertEqual(version("27.3", "21626.1.17.18.2", webKit: "21624.2.5.11.4", 26, 5), "26.5")
        XCTAssertEqual(version("26.4", "20624.1.16", webKit: "20621.3.11", 15, 6), "18.6")
    }

    func testSafariThatCantBeReadIsTheOneMacOSCameWith() {
        XCTAssertEqual(version(nil, nil, webKit: "21624.2.5", 26, 5), "26.5")
        XCTAssertEqual(version("27.3", nil, webKit: "21624.2.5", 26, 0), "26.0")
        XCTAssertEqual(version("27.3", "21626.1.17", webKit: nil, 15, 2), "18.2")
    }

    /// On this Mac, whatever it has: never a Safari newer than its engine.
    func testThisMacClaimsNoMoreThanItsWebKit() throws {
        let said = try XCTUnwrap(Web.userAgentName.split(separator: " ").first?.dropFirst("Version/".count))
        let major = try XCTUnwrap(Int(said.prefix { $0 != "." }))
        let mac = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        XCTAssertLessThanOrEqual(major, mac >= 26 ? mac : mac + 3)
    }
}
