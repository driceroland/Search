import Foundation
import XCTest
@testable import Search

/// chrome://extensions, which an extension opens to send you to its own
/// settings there, is Settings › Extensions here.
final class ChromeExtensionsPageTests: XCTestCase {
    func testChromesExtensionsPageIsSettingsExtensions() throws {
        let extensions = InternalPage(.settings, SettingsPanel.Page.extensions.rawValue)
        let addresses = ["chrome://extensions", "chrome://extensions/",
                         "CHROME://Extensions/?id=bhfeceecialgilpedkoflminjgcjljll"]
        for address in addresses {
            XCTAssertEqual(InternalPage(url: try XCTUnwrap(URL(string: address))), extensions, address)
        }
        XCTAssertEqual(extensions.url.absoluteString, "search://settings/extensions")
        // Only that page: Chrome's others have no place here yet.
        XCTAssertNil(InternalPage(url: try XCTUnwrap(URL(string: "chrome://settings"))))
        XCTAssertNil(InternalPage(url: try XCTUnwrap(URL(string: "chrome://flags"))))
    }
}
