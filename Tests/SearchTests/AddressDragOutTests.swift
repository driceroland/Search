import AppKit
import XCTest
@testable import Search

/// The address bar's words dragged out (#2447): they carry the page's link,
/// for a field or the tabs, and a .webloc named after the page, which is
/// what the Finder keeps. The drag itself (SwiftUI's) can't be made without
/// a pointer, so these read what the line hands it.
@MainActor
final class AddressDragOutTests: XCTestCase {
    func testAWebPageCarriesItsLinkAndAWeblocNamedAfterThePage() async throws {
        let page = "https://example.test/course?v=1#part"
        let provider = try XCTUnwrap(Browser.draggedLink(URL(string: page), named: "A course: part 1"))
        XCTAssertTrue(
            provider.registeredTypeIdentifiers.contains("public.url"),
            "\(provider.registeredTypeIdentifiers)"
        )
        XCTAssertTrue(
            provider.registeredTypeIdentifiers.contains("com.apple.web-internet-location"),
            "\(provider.registeredTypeIdentifiers)"
        )
        // The Finder's own .webloc names have a dash for a colon.
        XCTAssertEqual(provider.suggestedName, "A course- part 1")
        let carried = try await link(of: provider)
        XCTAssertEqual(carried?.absoluteString, page)
        let saved = try await weblocAddress(of: provider)
        XCTAssertEqual(saved, page)
    }

    /// A longer name is cut at 200 characters, its ".webloc" too, and one
    /// past 255 bytes is dropped for a generic name, so the title is clipped.
    func testALongTitleIsClippedToANameTheFinderKeeps() throws {
        let latin = try XCTUnwrap(Browser.draggedLink(
            URL(string: "https://example.test/"),
            named: String(repeating: "a", count: 300)
        ))
        XCTAssertEqual(latin.suggestedName, String(repeating: "a", count: 193))
        let chinese = try XCTUnwrap(Browser.draggedLink(
            URL(string: "https://example.test/"),
            named: String(repeating: "長", count: 100)
        ))
        XCTAssertEqual(chinese.suggestedName, String(repeating: "長", count: 85))
        let emoji = try XCTUnwrap(Browser.draggedLink(
            URL(string: "https://example.test/"),
            named: String(repeating: "👍🏽", count: 40)
        ))
        XCTAssertEqual(emoji.suggestedName, String(repeating: "👍🏽", count: 31))
    }

    func testOnlyAWebAddressDragsAndNeverItsPassword() async throws {
        let signedIn = try XCTUnwrap(Browser.draggedLink(URL(string: "https://me:made-up@example.test/a"), named: "A"))
        let carried = try await link(of: signedIn)
        XCTAssertEqual(carried?.absoluteString, "https://example.test/a")
        let saved = try await weblocAddress(of: signedIn)
        XCTAssertEqual(saved, "https://example.test/a")

        XCTAssertNil(Browser.draggedLink(nil, named: "New Tab"))
        XCTAssertNil(Browser.draggedLink(URL(string: "search://settings"), named: "Settings"))
        XCTAssertNil(Browser.draggedLink(URL(string: "file:///tmp/a.html"), named: "a.html"))
        XCTAssertNil(Browser.draggedLink(URL(string: "about:blank"), named: "about:blank"))
    }

    // MARK: - plumbing

    private func link(of provider: NSItemProvider) async throws -> URL? {
        try await withCheckedThrowingContinuation { done in
            _ = provider.loadObject(ofClass: URL.self) { url, error in
                if let error {
                    done.resume(throwing: error)
                } else {
                    done.resume(returning: url)
                }
            }
        }
    }

    /// The URL key of the promised .webloc, read while its copy is there.
    private func weblocAddress(of provider: NSItemProvider) async throws -> String? {
        try await withCheckedThrowingContinuation { done in
            _ = provider.loadFileRepresentation(forTypeIdentifier: "com.apple.web-internet-location") { file, error in
                if let error {
                    return done.resume(throwing: error)
                }
                let plist = file.flatMap { try? Data(contentsOf: $0) }
                    .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
                done.resume(returning: plist?["URL"] as? String)
            }
        }
    }
}
