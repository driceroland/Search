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

    /// The question that is up: the page's name for its request, and the
    /// words it is asked in.
    private struct Question {
        let asker: Asker
        let context: LAContext
        let words: String
        /// The Mac's own window for a security key, not Search's question.
        var onKey = false
    }
    private static var asking: Question?

    /// The question taken back, for whom nobody waits any more.
    private static func withdraw(_ question: Question) {
        question.context.invalidate()
        asking = nil
        if question.onKey { Passkeys.shared.cancel(token: question.asker.token) }
    }

    /// When the Mac's owner last said no to an extension, by its scope. It
    /// may ask again only once it has been used since: the click or key that
    /// brought the first question up lasts a few seconds, enough for a page
    /// to put it up over and over.
    private static var refused: [String: Date] = [:]

    /// Whether what you did then still speaks for the extension.
    static func stands(_ used: Date?, since refused: Date?, now: Date = Date()) -> Bool {
        guard let used, now.timeIntervalSince(used) < 5 else { return false }
        return refused.map { used > $0 } ?? true
    }

    /// In a test run: the question stays up until `ui confirm` answers it or
    /// its page takes it back, as it does for a person.
    static var waits = false
    /// What is being asked now, for the bench.
    static var words: String? { asking?.words }

    static func run(_ api: String, _ args: [Any], context: WKWebExtensionContext, owner: Extensions) async throws -> Any? {
        let body = args.first as? [String: Any] ?? [:]
        switch api {
        case "webauthn.available":
            return available
        case "webauthn.cancel":
            // Refused already, on the page's side.
            if let asking, asking.asker.token == body["token"] as? String { withdraw(asking) }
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
        let asker = try await asker(body, context: context, owner: owner)
        // Never from inside a website, nor from a private tab: a passkey is
        // kept on disk, and nothing made there is.
        guard !asker.framed, !asker.shy, body["crossOrigin"] as? Bool != true else { throw Refusal.notAllowed }
        let (rp, client) = try request("create", body, context: context, framed: false)
        // Its own alone: a site's passkeys belong to that site's pages, so
        // none is made here in a site's name, whatever it has access to.
        guard rp.contains("://") else { throw Refusal.notAllowed }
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
        let proof = try await ask(asker, words(context, for: rp), context: context, owner: owner)
        // Told only once the owner has answered, as WebAuthn wants it.
        if credentials(of: id, in: owner.defaults).contains(where: { $0.rp == rp && excluded.contains($0.id) }) {
            throw Refusal(name: "InvalidStateError", message: "The authenticator already holds one of the excluded credentials.")
        }
        guard let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, flags, nil),
              let key = try? SecureEnclave.P256.Signing.PrivateKey(accessControl: access, authenticationContext: proof)
        else { throw Refusal.notAllowed }
        let made = Credential(id: SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }, rp: rp, user: user, key: key.dataRepresentation)
        let data = authenticatorData(rp: rp, new: (made.id, key.publicKey))
        // Asked for more than none, Chrome's authenticator signs with the new
        // key itself; there is no other key to vouch for it.
        var signature: Data?
        if let wish = body["attestation"] as? String, wish != "none" {
            guard let signed = try? key.signature(for: data + Data(SHA256.hash(data: client))) else { throw Refusal.notAllowed }
            signature = signed.derRepresentation
        }
        // Kept last, once nothing can fail. Read again: another of its pages
        // may have changed the list while the question was up.
        keep(adding(made, to: credentials(of: id, in: owner.defaults)), for: id, in: owner.defaults)
        return Passkeys.registrationReply(id: made.id, clientData: client, attestation: attestation(data, signature: signature),
                                          transports: ["internal"], attachment: "platform")
    }

    private static func get(_ body: [String: Any], context: WKWebExtensionContext, owner: Extensions) async throws -> [String: Any] {
        let asker = try await asker(body, context: context, owner: owner)
        let (rp, client) = try request("get", body, context: context, framed: asker.framed)
        let named = (body["credentials"] as? [Any] ?? []).compactMap { Passkeys.data($0) }
        // The newest of several, where the page names none of them.
        guard available, let credential = credentials(of: context.uniqueIdentifier, in: owner.defaults)
            .last(where: { $0.rp == rp && (named.isEmpty || named.contains($0.id)) })
        else { return try await onKey(body, asker, rp: rp, context: context, owner: owner) }
        let proof = try await ask(asker, words(context, for: rp), context: context, owner: owner)
        let data = authenticatorData(rp: rp, new: nil)
        guard let key = try? SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: credential.key, authenticationContext: proof),
              let signature = try? key.signature(for: data + Data(SHA256.hash(data: client)))
        else { throw Refusal.notAllowed }
        return Passkeys.assertionReply(id: credential.id, clientData: client, authenticatorData: data,
                                       signature: signature.derRepresentation, user: credential.user, attachment: "platform")
    }

    /// A sign-in that names keys Search doesn't hold: a security key's, as
    /// Keeper's second step is (#2924). The Mac's own window asks for it, for
    /// a site the extension has access to (checked in `request`), and what
    /// is signed names the extension as the origin, as in Chrome. Only for a
    /// page of its own: a website's frame has the site's own request.
    private static func onKey(_ body: [String: Any], _ asker: Asker, rp: String, context: WKWebExtensionContext, owner: Extensions) async throws -> [String: Any] {
        guard !asker.framed, body["crossOrigin"] as? Bool != true, !rp.contains("://"), Passkeys.namesSecurityKey(body["keys"]),
              let challenge = Passkeys.data(body["challenge"]), let scheme = context.baseURL.scheme, let host = context.baseURL.host
        else { throw Refusal.notAllowed }
        let window = asker.web?.window
        return try await asked(asker, words(context, for: rp), onKey: true, context: context, owner: owner) { _ in
            // A popup's own window goes with it; the one it hangs on stays.
            let reply = await Passkeys.shared.useSecurityKey(rp: rp, origin: scheme + "://" + host, challenge: challenge, keys: body["keys"],
                                                             verification: body["verification"], token: asker.token, in: window?.parent ?? window)
            if let error = reply["error"] as? String { throw Refusal(name: error, message: reply["message"] as? String ?? "") }
            return reply
        }
    }

    /// What both begin with: whose passkey it is, and the client data that
    /// is signed. The origin is the extension's as WebKit knows it, never
    /// one the page names.
    private static func request(_ kind: String, _ body: [String: Any], context: WKWebExtensionContext, framed: Bool) throws -> (rp: String, client: Data) {
        guard let challenge = Passkeys.data(body["challenge"]), !challenge.isEmpty, let scheme = context.baseURL.scheme, let host = context.baseURL.host else {
            throw Refusal(name: "TypeError", message: "The request has no challenge.")
        }
        // As the page wrote it: Chrome refuses Example.com too.
        let rp = body["rp"] as? String ?? host
        guard may(rp, host: host, reaches: { ExtensionFetch.granted($0, to: context, allowDeclaredLoopback: false) }) else {
            throw Refusal(name: "SecurityError", message: "The relying party ID is not a registrable domain suffix of, nor equal to the current domain.")
        }
        let origin = scheme + "://" + host
        return (effective(rp, host: host, origin: origin),
                clientData(kind, challenge: challenge, origin: origin, crossOrigin: framed || body["crossOrigin"] as? Bool == true))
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
        // A last label that is a number makes it an address, however the rest
        // is written, or no host at all (127.1, 0x7f.1, example.1).
        guard rp.wholeMatch(of: #/[a-z0-9-]+(\.[a-z0-9-]+)+/#) != nil, rp.firstMatch(of: #/\.([0-9]+|0x[0-9a-f]*)$/#) == nil,
              let suffix = Passkeys.publicSuffix, !suffix(rp as CFString),
              let url = URL(string: "https://\(rp)/"), url.host == rp else { return false }
        return reaches(url)
    }

    // MARK: - the Mac's owner

    /// A test run's key asks nothing, as nobody is there to answer.
    private static var flags: SecAccessControlCreateFlags {
        Store.testing ? .privateKeyUsage : [.privateKeyUsage, .userPresence]
    }

    private static func ask(_ asker: Asker, _ words: String, context: WKWebExtensionContext, owner: Extensions) async throws -> LAContext {
        try await asked(asker, words, context: context, owner: owner) { question in
            guard await answered(question, words) else { throw Refusal.notAllowed }
            return question
        }
    }

    /// `answer`, with one question up at a time and only for who may ask,
    /// and what it gave only if who asked still waits for it.
    private static func asked<Answer>(_ asker: Asker, _ words: String, onKey: Bool = false, context: WKWebExtensionContext, owner: Extensions,
                                      _ answer: @MainActor (LAContext) async throws -> Answer) async throws -> Answer {
        // One whose page went without a word, its popup torn down, can't
        // keep everyone after it waiting.
        if let before = asking, await !before.asker.waits(), asking?.context === before.context { withdraw(before) }
        guard asking == nil else { throw Refusal.pending }
        guard let load = owner.load(of: context) else { throw Refusal.notAllowed }
        // Only for someone who is in Search: not out of the blue, over
        // another app, from an extension's page behind.
        guard Store.testing || NSApp.isActive else { throw Refusal.notAllowed }
        let question = LAContext()
        asking = Question(asker: asker, context: question, words: words, onKey: onKey)
        // The question takes the focus, which would close the popup that
        // asked, and its request with it.
        let release = ExtensionPopup.shared.hold(context.uniqueIdentifier)
        defer {
            if asking?.context === question { asking = nil }
            release()
        }
        let given: Answer
        do { given = try await answer(question) } catch {
            // Not where its page took the question back.
            if asking?.context === question { refused[owner.scoped(context.uniqueIdentifier)] = Date() }
            throw error
        }
        // Much can happen while it is up. The page that asked must still be
        // there and waiting, and the extension must be the one that was
        // loaded then: not removed, turned off or loaded again.
        guard await asker.waits(), asking?.context === question, owner.load(of: context) == load else { throw Refusal.notAllowed }
        return given
    }

    private static func answered(_ question: LAContext, _ words: String) async -> Bool {
        guard Store.testing else {
            return (try? await question.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: words)) == true
        }
        // A test run never puts the Mac's question up (as CardProof).
        while waits, asking?.context === question { try? await Task.sleep(for: .milliseconds(50)) }
        return asking?.context === question && Ask.testing == true
    }

    /// The question's words, after "Search is trying to": who asks, and the
    /// site where the passkey is for one.
    private static func words(_ context: WKWebExtensionContext, for rp: String) -> String {
        words(name: context.webExtension.displayName ?? "", for: rp.contains("://") ? nil : rp)
    }

    static func words(name: String, for site: String?) -> String {
        // Nothing in a name may close the quotes around it, or turn the
        // words after it around. An apostrophe does neither.
        let plain = String(String.UnicodeScalarView(name.unicodeScalars.filter {
            let about = $0.properties
            return !about.isBidiControl && ($0 == "'" || $0 == "\u{2019}" || !about.isQuotationMark)
                && (about.generalCategory != .control || about.isWhitespace)
        })).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let who = plain.isEmpty ? "an extension" : "\u{201C}\(plain.prefix(60))\u{201D}"
        return "let \(who) know it\u{2019}s you" + (site.map { " on \($0)" } ?? "")
    }

    // MARK: - the page that asks

    /// The page a request comes from, found by Search itself: the one that
    /// knows the request's name. WebKit doesn't say who sends a message.
    private struct Asker {
        let token: String
        /// In a frame of a website, not a page of the extension's own.
        let framed: Bool
        /// From a private tab, or a popup or panel over one.
        let shy: Bool
        weak var web: WKWebView?
        let frame: WKFrameInfo?

        @MainActor func waits() async -> Bool {
            guard let web else { return false }
            return await ExtensionAuthenticator.waiting(token, in: frame, of: web)
        }
    }

    private static func waiting(_ token: String, in frame: WKFrameInfo?, of web: WKWebView) async -> Bool {
        await ExtensionShims.holds(token, under: "search.ext.passkeyRequest", in: frame, of: web)
    }

    /// Only for an extension you have just used: its button, or a click or a
    /// key in one of its pages, in the last few seconds and since you last
    /// said no to it (stands), for a page of its own that is in sight; a
    /// click or a key in the website, for its frame there. Never a background or an offscreen page, which nobody sees.
    private static func asker(_ body: [String: Any], context: WKWebExtensionContext, owner: Extensions) async throws -> Asker {
        guard let token = body["token"] as? String, (1...128).contains(token.count) else { throw Refusal.notAllowed }
        let id = context.uniqueIdentifier, scope = owner.scoped(id)
        let tabs = owner.browsers.flatMap(\.tabs)
        if stands([Extensions.clicked[scope], Extensions.touched[scope]].compactMap({ $0 }).max(), since: refused[scope]) {
            // The one you touched first: most often it is that one. The popup
            // from the moment its button opens it: it loads, and may ask,
            // before it is measured and shown.
            let popup = ExtensionPopup.shared.owner === owner && ExtensionPopup.shared.extensionID == id ? ExtensionPopup.shared.view : nil
            var pages = [Extensions.touchedView[scope]?.view, popup]
            pages += owner.browsers.map { SidePanelPages.shared.web(in: $0) }
            pages += tabs.map(\.built)
            var seen: Set<ObjectIdentifier> = []
            for case let web? in pages where seen.insert(ObjectIdentifier(web)).inserted {
                guard let url = web.url, let scheme = url.scheme, Browser.extensionScheme(scheme), url.host()?.lowercased() == id.lowercased(),
                      Extensions.owner(of: web) === owner, ExtensionOffscreen.reasons(of: web) == nil,
                      Store.testing || (web.window != nil && !web.isHiddenOrHasHiddenAncestor) else { continue }
                var frame: WKFrameInfo?
                var found = await waiting(token, in: nil, of: web)
                if !found {
                    // A page of its own inside another of its own.
                    for inner in await ExtensionShims.childFrames(of: web, matchingExtension: id) where await waiting(token, in: inner, of: web) {
                        (found, frame) = (true, inner)
                        break
                    }
                }
                guard found else { continue }
                let tab = tabs.first { $0.built === web }
                // Its popup and its panel stand over the tab in front.
                let over = popup === web ? ExtensionPopup.shared.browser(for: id) ?? owner.browser
                    : owner.browsers.first { SidePanelPages.shared.web(in: $0) === web }
                let shy = (tab ?? over?.active)?.shy ?? !web.configuration.websiteDataStore.isPersistent
                try admit(shy, context)
                return Asker(token: token, framed: false, shy: shy, web: web, frame: frame)
            }
        }
        if stands(owner.pageTouched, since: refused[scope]), let web = owner.pageTouchedView, Store.testing || web.window != nil {
            for frame in await ExtensionShims.childFrames(of: web, matchingExtension: id) where await waiting(token, in: frame, of: web) {
                let shy = tabs.first { $0.built === web }?.shy ?? !web.configuration.websiteDataStore.isPersistent
                try admit(shy, context)
                return Asker(token: token, framed: true, shy: shy, web: web, frame: frame)
            }
        }
        throw Refusal.notAllowed
    }

    /// In a private tab, only an extension you let into them.
    private static func admit(_ shy: Bool, _ context: WKWebExtensionContext) throws {
        guard !shy || context.hasAccessToPrivateData else { throw Refusal.notAllowed }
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

    /// One passkey per site and user, as an authenticator keeps them: a new
    /// one takes the place of the one before, and is the newest.
    static func adding(_ made: Credential, to list: [Credential]) -> [Credential] {
        list.filter { $0.rp != made.rp || $0.user != made.user } + [made]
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
