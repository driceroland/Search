import SwiftUI

/// Copy only. Registration belongs to the client, consent to AgentControl.
struct AgentSetup: View {
    enum Client: String, CaseIterable {
        case codex = "Codex", claude = "Claude Code", desktop = "Claude Desktop", hermes = "Hermes"

        func setup(for path: String) -> String? {
            if self == .desktop {
                let config = ["mcpServers": ["search": ["command": path]]]
                guard let data = try? JSONEncoder().encode(config) else { return nil }
                return String(decoding: data, as: UTF8.self)
            }
            let executable = "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
            let program = self == .claude ? "claude" : rawValue.lowercased()
            return "\(program) mcp add search -- \(executable)"
        }
    }

    static var bundledHelper: URL? {
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/search-mcp")
        return FileManager.default.isExecutableFile(atPath: helper.path) ? helper : nil
    }

    let helper: URL
    let announce: (String) -> Void
    @State private var client = Client.codex

    var body: some View {
        Line("Connect a coding agent", client == .desktop
             ? "Merge the snippet into Claude Desktop’s configuration"
             : "Run the copied command in Terminal") {
            Picker("Client", selection: $client) {
                ForEach(Client.allCases, id: \.self) { Text($0.rawValue) }
            }
            .labelsHidden().fixedSize()
            Pill(client == .desktop ? "Copy JSON" : "Copy Command") {
                guard let text = client.setup(for: helper.path) else { return }
                NSPasteboard.general.clearContents()
                if NSPasteboard.general.setString(text, forType: .string) {
                    announce("Copied setup for \(client.rawValue)")
                }
            }
        }
    }
}
