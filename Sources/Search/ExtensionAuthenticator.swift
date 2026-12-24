import AppKit
import CryptoKit
import LocalAuthentication
import WebKit

/// Touch ID for an extension's own pages (navigator.credentials there).
///
/// A password manager that unlocks with a fingerprint in Chrome makes a
/// passkey from its popup, at chrome-extension://…, and asks for it at each
/// unlock: NordPass's does. WebKit answers WebAuthn only on websites, said
/// there was no authenticator, and refused every request, so NordPass's
/// biometric unlock couldn't be turned on. Apple's passkey sheet takes no
/// extension either: a passkey belongs to a site there.
///
/// So Search is the authenticator here, as Chrome is with its own: a P-256
/// key made in this Mac's Secure Enclave, which signs only once the Mac's
/// owner has said so with Touch ID, the watch or the Mac's password. What is
/// kept is the enclave's own sealed form of the key, of use on this Mac
/// alone, per extension and profile, and forgotten with the extension.
@available(macOS 15.4, *)
@MainActor
enum ExtensionAuthenticator {
    struct Credential: Codable, Equatable {
        let id: Data
        let rp: String
        let user: Data
        /// The Secure Enclave's sealed form, never the key itself.
        let key: Data
    }

    /// A refusal a page reads as the DOMException of that name.
    struct Refusal: Error, Equatable {
        let name: String
        let message: String
        static let notAllowed = Refusal(name: "NotAllowedError", message: "The operation either timed out or was not allowed.")
        static let pending = Refusal(name: "NotAllowedError", message: "A request is already pending.")
    }

    /// The question that is up, and the page's name for its request.
    private static var asking: (token: String, context: LAContext)?

    static func run(_ api: String, _ args: [Any], context: WKWebExtensionContext, owner: Extensions) async throws -> Any? {
        let body = args.first as? [String: Any] ?? [:]
        switch api {
        case "webauthn.available":
            return available
        case "webauthn.cancel":
            if let asking, asking.token == body["token"] as? String { asking.context.invalidate() }
            return nil
        case "webauthn.create", "webauthn.get":
            do {
                return api == "webauthn.create"
                    ? try await create(body, context: context, owner: owner)
                    : try await get(body, context: context, owner: owner)
            } catch let refusal as Refusal {
                return ["refused": refusal.name, "message": refusal.message]
            }
        default:
            throw ExtensionShims.Unsupported(what: "No such call: \(api)")
        }
    }

    /// Whether this Mac can hold such a key and has a way to ask its owner.
    static var available: Bool {
        SecureEnclave.isAvailable && LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    // MARK: - the two requests

    private static func create(_ body: [String: Any], context: WKWebExtensionContext, owner: Extensions) async throws -> [String: Any] {
        let (rp, client) = try request("create", body, context: context)
        guard let user = Passkeys.data(body["user"]), (1...64).contains(user.count) else {
            throw Refusal(name: "TypeError", message: "user.id must be between 1 and 64 bytes.")
        }
        // ES256 is the one algorithm the Secure Enclave signs with. None
        // named means the defaults, which it is among.
        let algorithms = body["algorithms"] as? [Int] ?? []
        guard algorithms.isEmpty || algorithms.contains(-7) else {
            throw Refusal(name: "NotSupportedError", message: "None of the algorithms asked for is supported.")
        }
        guard body["attachment"] as? String != "cross-platform", available else { throw Refusal.notAllowed }
        let id = context.uniqueIdentifier
        let excluded = Set((body["credentials"] as? [Any] ?? []).compactMap { Passkeys.data($0) })
        let known = credentials(of: id, in: owner.defaults).contains { $0.rp == rp && excluded.contains($0.id) }
        let proof = try await ask(body, context: context)
        // Told only once the owner has answered, as WebAuthn wants it.
        if known {
            throw Refusal(name: "InvalidStateError", message: "The authenticator already holds one of the excluded credentials.")
        }
        guard let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, flags, nil),
              let key = try? SecureEnclave.P256.Signing.PrivateKey(accessControl: access, authenticationContext: proof)
        else { throw Refusal.notAllowed }
        let made = Credential(id: SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }, rp: rp, user: user, key: key.dataRepresentation)
        // Read again: another of its pages may have changed the list while
        // the question was up.
        keep(credentials(of: id, in: owner.defaults) + [made], for: id, in: owner.defaults)
        let data = authenticatorData(rp: rp, new: (made.id, key.publicKey))
        // Asked for more than none, Chrome's authenticator signs with the new
        // key itself; there is no other key to vouch for it.
        var signature: Data?
        if let wish = body["attestation"] as? String, wish != "none" {
            guard let signed = try? key.signature(for: data + Data(SHA256.hash(data: client))) else { throw Refusal.notAllowed }
            signature = signed.derRepresentation
        }
        return Passkeys.registrationReply(id: made.id, clientData: client, attestation: attestation(data, signature: signature),
                                          transports: ["internal"], attachment: "platform")
    }

    private static func get(_ body: [String: Any], context: WKWebExtensionContext, owner: Extensions) async throws -> [String: Any] {
        let (rp, client) = try request("get", body, context: context)
        let named = (body["credentials"] as? [Any] ?? []).compactMap { Passkeys.data($0) }
        // The newest of several, where the page names none of them.
        guard available, let credential = credentials(of: context.uniqueIdentifier, in: owner.defaults)
            .last(where: { $0.rp == rp && (named.isEmpty || named.contains($0.id)) })
        else { throw Refusal.notAllowed }
        let proof = try await ask(body, context: context)
        let data = authenticatorData(rp: rp, new: nil)
        guard let key = try? SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: credential.key, authenticationContext: proof),
              let signature = try? key.signature(for: data + Data(SHA256.hash(data: client)))
        else { throw Refusal.notAllowed }
        return Passkeys.assertionReply(id: credential.id, clientData: client, authenticatorData: data,
                                       signature: signature.derRepresentation, user: credential.user, attachment: "platform")
    }

    /// What both begin with: whose passkey it is, and the client data that
    /// is signed. The origin is the extension's as WebKit knows it, never
    /// one the page names.
    private static func request(_ kind: String, _ body: [String: Any], context: WKWebExtensionContext) throws -> (rp: String, client: Data) {
        guard let challenge = Passkeys.data(body["challenge"]), let scheme = context.baseURL.scheme, let host = context.baseURL.host else {
            throw Refusal(name: "TypeError", message: "The request has no challenge.")
        }
        let rp = (body["rp"] as? String ?? host).lowercased()
        guard may(rp, host: host, reaches: { ExtensionFetch.granted($0, to: context, allowDeclaredLoopback: false) }) else {
            throw Refusal(name: "SecurityError", message: "The relying party ID is not a registrable domain suffix of, nor equal to the current domain.")
        }
        let origin = scheme + "://" + host
        return (effective(rp, host: host, origin: origin),
                clientData(kind, challenge: challenge, origin: origin, crossOrigin: body["crossOrigin"] as? Bool == true))
    }

    /// An extension's own id as the relying party stands for its whole
    /// origin, as in Chrome, which keeps it apart from a site's name that
    /// way. The server checks the hash of that: NordPass's refused a passkey
    /// made for the bare id ("invalid attestation").
    static func effective(_ rp: String, host: String, origin: String) -> String { rp == host ? origin : rp }

    /// Its own id, or a site it has access to, as in Chrome; never an
    /// address, nor a suffix anyone can register under.
    static func may(_ rp: String, host: String, reaches: (URL) -> Bool) -> Bool {
        if rp == host { return true }
        // inet_aton reads every way of writing an address (127.1, 0x7f.1).
        var address = in_addr()
        guard rp.contains("."), rp.wholeMatch(of: #/[a-z0-9-]+(\.[a-z0-9-]+)+/#) != nil, inet_aton(rp, &address) == 0,
              let suffix = Passkeys.publicSuffix, !suffix(rp as CFString),
              let url = URL(string: "https://\(rp)/"), url.host == rp else { return false }
        return reaches(url)
    }

    // MARK: - the Mac's owner

    /// A test run's key asks nothing, as nobody is there to answer.
    private static var flags: SecAccessControlCreateFlags {
        Store.testing ? .privateKeyUsage : [.privateKeyUsage, .userPresence]
    }

    private static func ask(_ body: [String: Any], context: WKWebExtensionContext) async throws -> LAContext {
        guard asking == nil else { throw Refusal.pending }
        let question = LAContext()
        // A test run never puts the Mac's question up (as CardProof).
        if Store.testing {
            guard Ask.testing == true else { throw Refusal.notAllowed }
            return question
        }
        // Only for someone who is in Search: not out of the blue, over
        // another app, from an extension's page behind.
        guard NSApp.isActive else { throw Refusal.notAllowed }
        asking = (body["token"] as? String ?? "", question)
        // The question takes the focus, which would close the popup that
        // asked, and its request with it.
        let release = ExtensionPopup.shared.hold(context.uniqueIdentifier)
        defer {
            asking = nil
            release()
        }
        let name = (context.webExtension.displayName ?? "an extension").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard (try? await question.evaluatePolicy(.deviceOwnerAuthentication,
                                                  localizedReason: "let \u{201C}\(name.prefix(60))\u{201D} know it\u{2019}s you")) == true
        else { throw Refusal.notAllowed }
        return question
    }

    // MARK: - what is kept

    private static func slot(_ id: String) -> String { "extensions.passkeys.\(id)" }

    static func credentials(of id: String, in defaults: UserDefaults) -> [Credential] {
        defaults.data(forKey: slot(id)).flatMap { try? JSONDecoder().decode([Credential].self, from: $0) } ?? []
    }

    static func keep(_ credentials: [Credential], for id: String, in defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(credentials) else { return }
        defaults.set(data, forKey: slot(id))
    }

    static func forget(_ id: String, in defaults: UserDefaults) { defaults.removeObject(forKey: slot(id)) }

    // MARK: - WebAuthn's bytes

    static func clientData(_ kind: String, challenge: Data, origin: String, crossOrigin: Bool) -> Data {
        Data(#"{"type":"webauthn.\#(kind)","challenge":"\#(Passkeys.text(challenge))","origin":"\#(origin)","crossOrigin":\#(crossOrigin)}"#.utf8)
    }

    /// The relying party's hash, the flags (present and verified, and for a
    /// new one its key), a count that stays 0 as passkeys' does, and for a
    /// new one no model, its id and its public key as COSE writes it.
    static func authenticatorData(rp: String, new: (id: Data, key: P256.Signing.PublicKey)?) -> Data {
        var data = Data(SHA256.hash(data: Data(rp.utf8))) + Data([new == nil ? 0x05 : 0x45]) + Data(count: 4)
        guard let new else { return data }
        let point = new.key.rawRepresentation
        data += Data(count: 16) + Data([UInt8(new.id.count >> 8), UInt8(new.id.count & 0xFF)]) + new.id
        data += Data([0xA5, 0x01, 0x02, 0x03, 0x26, 0x20, 0x01, 0x21, 0x58, 0x20]) + point.prefix(32)
        data += Data([0x22, 0x58, 0x20]) + point.suffix(32)
        return data
    }

    /// The attestation object: one that attests nothing (`none`), or with a
    /// signature the new key's own over what was made (`packed`).
    static func attestation(_ data: Data, signature: Data? = nil) -> Data {
        let bytes = { (value: Data) in
            (value.count < 256 ? Data([0x58, UInt8(value.count)]) : Data([0x59, UInt8(value.count >> 8), UInt8(value.count & 0xFF)])) + value
        }
        var object = Data([0xA3, 0x63]) + Data("fmt".utf8)
        object += signature == nil ? Data([0x64]) + Data("none".utf8) : Data([0x66]) + Data("packed".utf8)
        object += Data([0x67]) + Data("attStmt".utf8)
        if let signature {
            object += Data([0xA2, 0x63]) + Data("alg".utf8) + Data([0x26, 0x63]) + Data("sig".utf8) + bytes(signature)
        } else {
            object += Data([0xA0])
        }
        return object + Data([0x68]) + Data("authData".utf8) + bytes(data)
    }
}
