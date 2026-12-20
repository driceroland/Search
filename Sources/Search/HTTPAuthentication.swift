import AppKit

struct HTTPAuthSpace: Codable, Hashable {
    let scheme: String
    let host: String
    let port: Int
    let realm: String?
    let method: String

    init?(_ space: URLProtectionSpace) {
        let scheme = space.protocol?.lowercased() ?? ""
        guard !space.isProxy(),
              ["http", "https"].contains(scheme),
              !space.host.isEmpty,
              [
                  NSURLAuthenticationMethodHTTPBasic,
                  NSURLAuthenticationMethodHTTPDigest,
                  NSURLAuthenticationMethodNTLM,
              ].contains(space.authenticationMethod) else {
            return nil
        }
        self.scheme = scheme
        host = space.host.lowercased()
        port = space.port == 0 ? (scheme == "https" ? 443 : 80) : space.port
        realm = space.realm.flatMap { $0.isEmpty ? nil : $0 }
        method = space.authenticationMethod
    }

    var origin: String {
        let standard = (scheme == "https" && port == 443) || (scheme == "http" && port == 80)
        let authority = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        return "\(scheme)://\(authority)" + (standard ? "" : ":\(port)")
    }

    var id: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: try! encoder.encode(self), as: UTF8.self)
    }
}

struct HTTPAuthCredential: Codable, Hashable {
    let user: String
    let password: String

    var credential: URLCredential {
        URLCredential(user: user, password: password, persistence: .forSession)
    }
}

enum HTTPAuthentication {
    /// Whether a sign-in may be filled and remembered: only when the server
    /// asking is the page the tab is on, as Browser.trust judges it. A
    /// picture, a script or a frame from another server gets the plain
    /// prompt, with Remember off.
    static func forPage(_ pageHost: String?, asking host: String) -> Bool {
        guard let pageHost, !pageHost.isEmpty else {
            return false
        }
        return pageHost.lowercased() == host.lowercased()
    }

    /// Unchecking Remember forgets the sign-in the prompt was filled with,
    /// even when another name was typed over it.
    static func submit(
        _ credential: HTTPAuthCredential,
        for space: HTTPAuthSpace,
        remember: Bool,
        remembered: String? = nil
    ) -> Bool {
        if remember {
            guard !credential.password.isEmpty else {
                return true
            }
            return Vault.save(
                host: space.host,
                user: credential.user,
                password: credential.password,
                used: Date(),
                http: space
            )
        }
        return Set([credential.user, remembered].compactMap { $0 })
            .map { Vault.forgetHTTP(space, user: $0) }.allSatisfy { $0 }
    }
}

@MainActor
final class HTTPAuthPrompt {
    static var answerInTest: ((HTTPAuthPrompt, @escaping (NSApplication.ModalResponse) -> Void) -> Void)?

    let alert = NSAlert()
    let name = NSTextField(frame: NSRect(x: 0, y: 60, width: 260, height: 24))
    let password = NSSecureTextField(frame: NSRect(x: 0, y: 28, width: 260, height: 24))
    let remember = NSButton(checkboxWithTitle: "Remember this sign-in", target: nil, action: nil)

    init(space: URLProtectionSpace, failures: Int, canRemember: Bool) {
        alert.messageText = "\(HTTPAuthSpace(space)?.origin ?? space.host) asks you to sign in"
        alert.informativeText = space.realm.map { "“\($0)”" } ?? "The site wants a name and a password."
        if failures > 0 {
            alert.informativeText += "\nThat wasn't accepted. Try again."
        }
        alert.addButton(withTitle: "Sign In")
        alert.addButton(withTitle: "Cancel")
        name.placeholderString = "Name"
        password.placeholderString = "Password"
        for field in [name, password] {
            field.cell?.usesSingleLineMode = true
            field.cell?.wraps = false
            field.cell?.isScrollable = true
        }
        name.nextKeyView = password
        password.nextKeyView = remember
        remember.frame = NSRect(x: 0, y: 0, width: 260, height: 20)
        remember.isEnabled = canRemember
        remember.toolTip = canRemember ? "Keep this sign-in in the macOS keychain" : "This sign-in is for this session only"
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 84))
        [name, password, remember].forEach { box.addSubview($0) }
        alert.accessoryView = box
        alert.window.initialFirstResponder = name
    }

    var credential: HTTPAuthCredential {
        HTTPAuthCredential(user: name.stringValue, password: password.stringValue)
    }
}
