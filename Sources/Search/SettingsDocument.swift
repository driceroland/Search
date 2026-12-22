import CryptoKit
import Foundation
import UniformTypeIdentifiers

/// The signature covers the exact bytes on disk, including the version and
/// public key. A stranger can sign a file too. No import decision depends
/// on who signed it.
struct SettingsDocument {
    static let suffix = "searchconfig"
    static let type = UTType(exportedAs: "com.officecommun.search.settings", conformingTo: .data)
    private static let header = Data("Search Settings\u{0}\u{1}".utf8)
    private static let keySize = 65   // P-256 uncompressed X9.63
    private static let signatureSize = 64

    enum Value: Codable, Equatable {
        case toggle(Bool), option(String), number(Double), shortcut(KeyCombo?)
        case rules(String), subscriptions([String])
    }

    struct Entry: Codable, Equatable, Identifiable {
        let id: String
        let value: Value
        init(_ id: String, _ value: Value) {
            self.id = id
            self.value = value
        }
    }

    let entries: [Entry]
    let signer: Data?

    enum Failure: LocalizedError {
        case malformed, signature, changed, key
        var errorDescription: String? {
            switch self {
            case .malformed: "The settings document is damaged or unsupported."
            case .signature: "The signature doesn’t match this file. Nothing was imported."
            case .changed: "Your settings changed during review. Open the file again to review the new changes."
            case .key: "Search couldn’t access its signing key."
            }
        }
    }

    static func encode(_ entries: [Entry], using key: P256.Signing.PrivateKey) throws -> Data {
        try check(entries)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let message = try header + key.publicKey.x963Representation + encoder.encode(entries)
        guard message.count + signatureSize <= SettingsTransfer.byteLimit else { throw SettingsTransfer.FileError.size }
        return try message + key.signature(for: message).rawRepresentation
    }

    private static func check(_ entries: [Entry]) throws {
        guard !entries.isEmpty, entries.count <= 1024,
              entries.allSatisfy({ !$0.id.isEmpty && $0.id.utf8.count <= 128 }),
              Set(entries.map(\.id)).count == entries.count else { throw Failure.malformed }
    }

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= SettingsTransfer.byteLimit else { throw SettingsTransfer.FileError.size }
        guard data.count > header.count + keySize + signatureSize,
              data.starts(with: header) else { throw Failure.malformed }
        let message = data.dropLast(signatureSize)
        let bytes = message.dropFirst(header.count).prefix(keySize)
        guard let key = try? P256.Signing.PublicKey(x963Representation: bytes),
              let signature = try? P256.Signing.ECDSASignature(rawRepresentation: data.suffix(signatureSize)),
              key.isValidSignature(signature, for: message) else { throw Failure.signature }
        let payload = Data(message.dropFirst(header.count + keySize))
        guard payload.starts(with: "bplist00".utf8),
              let entries = try? PropertyListDecoder().decode([Entry].self, from: payload) else {
            throw Failure.malformed
        }
        try check(entries)
        return Self(entries: entries, signer: Data(bytes))
    }

    static func recognizes(_ url: URL) -> Bool {
        url.isFileURL && url.pathExtension.lowercased() == suffix
    }

    @MainActor
    static func read(_ url: URL) throws -> Self? {
        if recognizes(url) {
            return try decode(ImportRead.data(url, limit: SettingsTransfer.byteLimit))
        }
        guard let old = try SettingsTransfer.read(url) else { return nil }
        return Self(entries: SettingsCatalog.convert(old), signer: nil)
    }

    var fingerprint: String? {
        signer.map { SHA256.hash(data: $0).map { String(format: "%02X", $0) }.joined() }
    }
}

@MainActor
enum SettingsSigner {
    private static let vault = KeychainVault(service: "com.officecommun.search.settings-signing", account: "v1")
    private static let temporary = P256.Signing.PrivateKey()

    /// A test or a build without a provisioned access group must never
    /// reach the person's keychain. Its exports carry a session key.
    static var sessionOnly: Bool { Store.testing || KeychainVault.group == nil }

    static func signingKey() throws -> P256.Signing.PrivateKey {
        if sessionOnly { return temporary }
        return try loadOrCreate(in: vault)
    }

    static func loadOrCreate(in storage: AgentVault) throws -> P256.Signing.PrivateKey {
        guard storage.usable else { throw SettingsDocument.Failure.key }
        if let saved = storage.read() {
            return try P256.Signing.PrivateKey(rawRepresentation: saved)
        }
        let key = P256.Signing.PrivateKey()
        let saved = (storage as? KeychainVault)?.insert(key.rawRepresentation) ?? storage.write(key.rawRepresentation)
        guard saved else { throw SettingsDocument.Failure.key }
        return key
    }

    static func isLocal(_ signer: Data) -> Bool {
        if sessionOnly { return signer == temporary.publicKey.x963Representation }
        guard let data = vault.read(), let key = try? P256.Signing.PrivateKey(rawRepresentation: data) else { return false }
        return signer == key.publicKey.x963Representation
    }
}
