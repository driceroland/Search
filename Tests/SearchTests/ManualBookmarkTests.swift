import XCTest
@testable import Search

@MainActor
final class ManualBookmarkTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testSavesTheTypedAddressAndName() throws {
        let file = "manual-bookmark-create.json"
        let bookmarks = Bookmarks(file: file)
        let original = "http://example.com/go?next=%2Fkeep#section"
        let saved = try XCTUnwrap(bookmarks.add(address: " \(original)\n", title: " Original address "))

        XCTAssertEqual(saved.title, "Original address")
        XCTAssertEqual(saved.url, original)
        Disk.drain()
        XCTAssertEqual(Bookmarks(file: file).roots, [saved])
    }

    func testAnUnnamedBookmarkUsesItsAddressAndAnExistingBookmarkKeepsItsPlace() throws {
        let bookmarks = Bookmarks(file: "manual-bookmark-duplicate.json")
        let address = "example.com/reference"
        let saved = try XCTUnwrap(bookmarks.add(address: address, title: " \n"))
        XCTAssertEqual(saved.url, "https://\(address)")
        XCTAssertEqual(saved.title, address)

        let folder = bookmarks.insert(.folder("Reading", []), into: nil)
        bookmarks.move(saved.id, into: folder.id)
        XCTAssertEqual(bookmarks.add(address: "https://\(address)", title: "Another name"), saved)
        XCTAssertEqual(bookmarks.count, 1)
        XCTAssertEqual(bookmarks.parent(of: saved.id), folder.id)
    }

    func testInvalidAddressesAreNotSaved() {
        let bookmarks = Bookmarks(file: "manual-bookmark-invalid.json")
        for address in ["", "two words", "https://", "http:///missing-host", "javascript:void(0)"] {
            XCTAssertNil(bookmarks.add(address: address, title: "Example"), address)
        }
        XCTAssertTrue(bookmarks.isEmpty)
    }
}
