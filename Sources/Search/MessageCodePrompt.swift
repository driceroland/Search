import AppKit
import Combine
import Security

/// AppKit owns the suggestion and presents the confirmation above the browser window.
@MainActor
final class MessageCodePrompt: NSObject, NSTextFieldDelegate {
    let alert = NSAlert()
    let input = NSSecureTextField(frame: CGRect(x: 0, y: 0, width: 280, height: 24))
    private let fill: NSButton
    private(set) var invalidated = false
    private var cancellation: AnyCancellable?

    /// WebKit can display an HTTPS page after a certificate warning. Verify
    /// its supplied chain against the destination host without fetching an
    /// intermediate. A browser certificate exception doesn't authorize autofill.
    static func trusts(_ trust: SecTrust, host: String) async -> Bool {
        await Task.detached {
            guard let chain = SecTrustCopyCertificateChain(trust) else { return false }
            var local: SecTrust?
            guard SecTrustCreateWithCertificates(chain, SecPolicyCreateSSL(true, host as CFString), &local) == errSecSuccess,
                  let local, SecTrustSetNetworkFetchAllowed(local, false) == errSecSuccess else { return false }
            return SecTrustEvaluateWithError(local, nil)
        }.value
    }

    init(origin: String) {
        fill = alert.addButton(withTitle: "Fill")
        super.init()
        input.contentType = .oneTimeCode
        input.placeholderString = "Verification code"
        input.setAccessibilityLabel("Verification code")
        input.delegate = self
        alert.messageText = "Fill a verification code for \(origin)?"
        alert.informativeText = "Choose a code suggested by macOS, or type it here. Check that the message is for this site before filling."
        alert.accessoryView = input
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        alert.window.initialFirstResponder = input
        fill.isEnabled = false
    }

    func controlTextDidChange(_ notification: Notification) {
        fill.isEnabled = !input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func cancelWhen(_ invalidation: AnyPublisher<Void, Never>) {
        cancellation = invalidation.first().sink { [weak self] in self?.invalidate() }
    }

    func present(in window: NSWindow, stillCurrent: @escaping () -> Bool,
                 closed: @escaping () -> Void, deliver: @escaping (String) -> Void) {
        alert.beginSheetModal(for: window) { [self] response in
            cancellation = nil
            closed()
            finish(response, stillCurrent: stillCurrent, deliver: deliver)
        }
    }

    func invalidate() {
        invalidated = true
        input.abortEditing()
        input.stringValue = ""
        fill.isEnabled = false
        alert.window.sheetParent?.endSheet(alert.window, returnCode: .cancel)
    }

    func finish(_ response: NSApplication.ModalResponse, stillCurrent: () -> Bool, deliver: (String) -> Void) {
        let accepted = !invalidated && response == .alertFirstButtonReturn && stillCurrent()
        invalidated = true
        let code = accepted ? input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        input.stringValue = ""
        fill.isEnabled = false
        if !code.isEmpty { deliver(code) }
    }
}
