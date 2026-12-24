import XCTest
@testable import Search

/// View › Toggle Dark Mode (#2758): the other of light and dark, found from
/// the address field by "dark", "light" or "theme".
@MainActor
final class ToggleLookTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testGoesToTheOther() {
        XCTAssertEqual(Look.light.opposite(darkNow: true), .dark)
        XCTAssertEqual(Look.dark.opposite(darkNow: false), .light)
        XCTAssertEqual(Look.system.opposite(darkNow: true), .light)
        XCTAssertEqual(Look.system.opposite(darkNow: false), .dark)
    }

    func testFoundFromTheAddressField() throws {
        let command = try XCTUnwrap(Command.named("view.look"))
        XCTAssertNil(command.defaultKey)
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        for typed in ["dark", "light", "dark mode", "theme"] {
            XCTAssertTrue(AddressCommand.listed(typed, in: browser).contains(.menu("view.look")), typed)
        }
    }
}
