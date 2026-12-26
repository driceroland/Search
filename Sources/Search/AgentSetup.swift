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
            let command = self == .claude ? "claude mcp add --scope user" : "\(rawValue.lowercased()) mcp add"
            return "\(command) search -- \(executable)"
        }
    }

    // Commands outlive this launch. A mounted image or a translocated
    // copy has no stable path to give to another app.
    static func helperURL(in app: URL) -> URL? {
        let path = app.standardizedFileURL.pathComponents
        guard !path.starts(with: ["/", "Volumes"]), !path.contains("AppTranslocation") else { return nil }
        return app.appendingPathComponent("Contents/Helpers/search-mcp")
    }

    static var bundledHelper: URL? {
        guard let helper = helperURL(in: Bundle.main.bundleURL) else { return nil }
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
