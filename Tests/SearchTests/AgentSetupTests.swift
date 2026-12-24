import XCTest
@testable import Search

final class AgentSetupTests: XCTestCase {
    func testCommandsQuoteTheWholePath() {
        let path = "/Ann's $(test)/Search.app/Contents/Helpers/search-mcp"
        for (client, command) in [(AgentSetup.Client.codex, "codex"), (.claude, "claude"), (.hermes, "hermes")] {
            XCTAssertEqual(client.setup(for: path),
                           "\(command) mcp add search -- '/Ann'\\''s $(test)/Search.app/Contents/Helpers/search-mcp'")
        }
    }

    func testDesktopKeepsTheLiteralPath() throws {
        let path = "/Apps/\"Search\" 🪐.app/Contents/Helpers/search-mcp"
        let text = try XCTUnwrap(AgentSetup.Client.desktop.setup(for: path))
        let config = try JSONDecoder().decode([String: [String: [String: String]]].self, from: Data(text.utf8))
        XCTAssertEqual(config, ["mcpServers": ["search": ["command": path]]])
    }
}
