import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class SettingsSelection: ObservableObject {
    @Published var ids: Set<String>
    init(_ plan: SettingsPlan) { ids = plan.defaults }
}

struct SettingsReview: View {
    let plan: SettingsPlan
    @ObservedObject var selection: SettingsSelection
    let fingerprint: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let fingerprint {
                DisclosureGroup("Signing key fingerprint (SHA-256)") {
                    Text(verbatim: fingerprint)
                        .font(.system(size: 10, design: .monospaced)).textSelection(.enabled)
                }
            }
            HStack {
                Text("\(selection.ids.count) of \(plan.rows.count) selected").fontWeight(.medium)
                Spacer()
                Button("Reset Selection") { selection.ids = plan.defaults }
                Button("Clear") { selection.ids = [] }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(plan.rows) { row in
                        VStack(alignment: .leading, spacing: 4) {
                            Toggle(isOn: Binding(get: { selection.ids.contains(row.id) }, set: { on in
                                if on { selection.ids.insert(row.id) } else { selection.ids.remove(row.id) }
                            })) {
                                Text(verbatim: row.title).fontWeight(.medium)
                            }.toggleStyle(.checkbox)
                            VStack(alignment: .leading, spacing: 3) {
                                if let warning = row.warning {
                                    Label(warning, systemImage: "exclamationmark.triangle")
                                        .font(.callout)
                                }
                                // Looking inside a list must never toggle consent.
                                if row.id == "shield.myFilters" || row.id == "shield.lists" {
                                    DisclosureGroup("Review contents") {
                                        ScrollView {
                                            Text(verbatim: row.detail).font(.system(.caption, design: .monospaced))
                                                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                                        }.frame(height: 120)
                                    }
                                } else {
                                    Text(verbatim: row.detail).foregroundStyle(.secondary)
                                }
                            }.padding(.leading, 21)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
                        Divider()
                    }
                }.padding(.horizontal, 12)
            }
            .background(.background, in: RoundedRectangle(cornerRadius: 8))
            if plan.skipped > 0 {
                Text("Unsupported or invalid entries skipped: \(plan.skipped)").font(.callout)
            }
        }.frame(width: 440, height: 350)
    }

    @MainActor
    static func choose(_ plan: SettingsPlan, document: SettingsDocument?) -> Set<String>? {
        let selection = SettingsSelection(plan)
        let alert = NSAlert()
        if let document {
            alert.messageText = "Review settings to import"
            if let signer = document.signer {
                alert.informativeText = SettingsSigner.isLocal(signer)
                    ? (SettingsSigner.sessionOnly ? "Signed in this session." : "Signed with this Mac’s Search key.")
                    : "Valid signature from an unverified sender. Review each change before importing."
            } else {
                alert.informativeText = "This earlier settings file is unsigned. Review each change before importing."
            }
        } else {
            alert.messageText = "Choose settings to export"
            alert.informativeText = "Anyone with the file can read its contents. Search signs the file to detect changes."
            if SettingsSigner.sessionOnly { alert.informativeText += " This signing key lasts for this session only." }
        }
        let host = NSHostingView(rootView: Self(plan: plan, selection: selection, fingerprint: document?.fingerprint))
        host.frame.size = host.fittingSize
        alert.accessoryView = host
        let proceed = alert.addButton(withTitle: document == nil ? "Continue" : "Import")
        let cancel = alert.addButton(withTitle: "Cancel")
        alert.window.defaultButtonCell = nil
        proceed.keyEquivalent = ""
        cancel.keyEquivalent = "\u{1b}"
        let binding = selection.$ids.sink { proceed.isEnabled = !$0.isEmpty }
        defer { binding.cancel() }
        guard alert.runModal() == .alertFirstButtonReturn, !selection.ids.isEmpty else { return nil }
        return selection.ids
    }
}

extension Browser {
    func exportSettings() {
        do {
            let entries = SettingsPlan.capture(prefs, filters: .shared, shortcuts: .shared)
            let plan = try SettingsPlan(entries, prefs: prefs, filters: .shared, shortcuts: .shared, exporting: true)
            guard let ids = SettingsReview.choose(plan, document: nil) else { return }
            let panel = NSSavePanel()
            panel.allowedContentTypes = [SettingsDocument.type]
            panel.nameFieldStringValue = "Search Settings." + SettingsDocument.suffix
            guard panel.runModal() == .OK, let file = panel.url else { return }
            let data = try SettingsDocument.encode(plan.selected(ids), using: SettingsSigner.signingKey())
            try data.write(to: file, options: .atomic)
            announce("Settings exported", file: file)
        } catch {
            announce("Couldn't save settings: \(error.localizedDescription)")
        }
    }

    func takeSettingsFile(_ file: URL) -> Bool {
        do {
            guard let document = try SettingsDocument.read(file) else { return false }
            let plan = try SettingsPlan(document.entries, prefs: prefs, filters: .shared, shortcuts: .shared)
            if plan.rows.isEmpty {
                announce(plan.skipped == 0 ? "Settings already match" : "No supported changes in this file")
            } else if let ids = SettingsReview.choose(plan, document: document) {
                try plan.apply(ids)
                announce("Settings imported")
            }
        } catch {
            announce("Couldn't import settings: \(error.localizedDescription)")
        }
        return true
    }
}
