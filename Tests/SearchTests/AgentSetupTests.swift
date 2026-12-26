import XCTest
@testable import Search

final class AgentSetupTests: XCTestCase {
    func testCommandsQuoteTheWholePath() {
        let path = "/Ann's $(test)/Search.app/Contents/Helpers/search-mcp"
        for (client, command) in [(AgentSetup.Client.codex, "codex mcp add"), (.claude, "claude mcp add --scope user"), (.hermes, "hermes mcp add")] {
            XCTAssertEqual(client.setup(for: path),
                           "\(command) search -- '/Ann'\\''s $(test)/Search.app/Contents/Helpers/search-mcp'")
        }
    }

    func testOnlyOfferCommandsForStablePaths() {
        XCTAssertNil(AgentSetup.helperURL(in: URL(fileURLWithPath: "/Volumes/Search/Search.app")))
        XCTAssertNil(AgentSetup.helperURL(in: URL(fileURLWithPath: "/private/tmp/AppTranslocation/123/d/Search.app")))
        for base in ["/Applications", "/VolumesLocal", "/Users/Ann/Applications"] {
            let app = URL(fileURLWithPath: base + "/Search.app")
            XCTAssertEqual(AgentSetup.helperURL(in: app)?.path, app.path + "/Contents/Helpers/search-mcp")
        }
    }

    func testDesktopKeepsTheLiteralPath() throws {
        let path = "/Apps/\"Search\" 🪐.app/Contents/Helpers/search-mcp"
        let text = try XCTUnwrap(AgentSetup.Client.desktop.setup(for: path))
        let config = try JSONDecoder().decode([String: [String: [String: String]]].self, from: Data(text.utf8))
        XCTAssertEqual(config, ["mcpServers": ["search": ["command": path]]])
    }
}
