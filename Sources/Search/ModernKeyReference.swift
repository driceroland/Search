import AppKit
import SwiftUI

extension Browser {
    func showModernKeyReference() {
        guard let window, window.attachedSheet == nil else { return }
        let sheet = NSPanel(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        sheet.title = "Single-Key Shortcuts"
        let close = { [weak window, weak sheet] in
            if let sheet { window?.endSheet(sheet) }
        }
        sheet.contentViewController = NSHostingController(rootView: ModernKeyReference(close: close))
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.window === sheet, event.modifierFlags.intersection([.shift, .option, .command, .control]).isEmpty,
                  event.keyCode == 53 || event.charactersIgnoringModifiers?.lowercased() == "c" else { return event }
            if !event.isARepeat { close() }
            return nil
        }
        window.beginSheet(sheet) { _ in
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }
}

private struct ModernKeyReference: View {
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Single-Key Shortcuts").font(.headline)
                Spacer()
                Pill("Done", action: close)
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(ModernKeys.bindings, id: \.keys) { binding in
                    HStack(spacing: 8) {
                        Text(binding.keys.joined(separator: " or "))
                            .font(.system(.callout, design: .monospaced))
                            .foregroundStyle(Palette.ink)
                        Text(binding.title).font(.callout)
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(20)
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
    }
}
