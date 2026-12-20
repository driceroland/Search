import CryptoKit
import Foundation
import Security

// Chrome extensions, straight from the Chrome Web Store.
//
// An extension there is a .crx: a zip with a signed header in front of it.
// It is fetched from the same public update address every Chromium browser
// asks, the header is checked, and the zip is unpacked into the app's own
// folder for WebKit to load.
//
// The check that matters: a Chrome extension's id is not a name anybody
// chose — it is the first sixteen bytes of the SHA-256 of its public key,
// written as letters a to p. So the header must carry a public key that
// hashes to the id that was asked for, and a signature by that key over the
// zip that came with it. A file that was altered on the way, or an
// extension passed off under another's id, fails one or the other.

enum Crx {
    enum Refused: LocalizedError {
        case notAnID, download(Int), empty, notCrx, unsignedOrWrong, unpack, theme

        var errorDescription: String? {
            switch self {
            case .notAnID:
                return "That isn't a Chrome Web Store link or extension id"
            case .download(let code):
                return "The Chrome Web Store answered \(code)"
            case .empty:
                return "The Chrome Web Store has nothing for that id — it may have been taken down, or only exist for old versions of Chrome"
            case .notCrx:
                return "What came back isn't a Chrome extension"
            case .unsignedOrWrong:
                return "The extension's signature doesn't hold up"
            case .unpack:
                return "The extension couldn't be unpacked"
            case .theme:
                return "Chrome themes aren't supported in Search. Colour a space from its menu › Colour…, or choose a new tab's picture in Settings › Themes"
            }
        }
    }

    /// A Chrome theme: a manifest with "theme", which only Chrome's own
    /// window draws from. Search has nothing to paint with it, so it would
    /// install and change nothing (idea 1326): refused, saying where
    /// Search's own colours are.
    static func isTheme(_ folder: URL) -> Bool {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("manifest.json")),
              let manifest = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return false
        }
        return manifest["theme"] != nil
    }

    /// The version of Chrome the store is told it is talking to, and the one
    /// extensions see in navigator.userAgent (ExtensionShims). Some set a
    /// minimum; the store refuses to hand those to a browser that says it
    /// is older, and some turn a feature off below a version: 1Password
    /// opens its popup to unlock only from Chrome 149, so at 140 its button
    /// in a field did nothing while it was locked (#685). Kept at Chrome's
    /// stable version (156 on 24 Oct 2026); look again every few releases.
    static let chromeVersion = "156.0.0.0"

    /// The id Chrome gives a folder loaded unpacked, from its real path:
    /// native messaging hosts shipped for such a folder list this id. The
    /// manifest's "key" is ignored, as nothing checks it and store keys are
    /// public, so a folder could otherwise take any extension's id.
    static func unpackedID(for folder: URL) -> String {
        letters(Array(SHA256.hash(data: Data(realPath(of: folder).utf8)).prefix(16)))
    }

    /// Where a folder really is, every link on the way resolved.
    static func realPath(of folder: URL) -> String {
        realpath(folder.path, nil).map { real in
            defer { free(real) }
            return String(cString: real)
        } ?? folder.standardizedFileURL.path
    }

    private static let idExpression = try! NSRegularExpression(pattern: "(?<![a-z])([a-p]{32})(?![a-z])")
    private static let storeDetailExpression =
        try! NSRegularExpression(pattern: #"^/detail/(?:[^/]+/)?([a-p]{32})(?:/.*)?$"#)
    private static let webstoreDetailExpression =
        try! NSRegularExpression(pattern: #"^/webstore/detail/(?:[^/]+/)?([a-p]{32})(?:/.*)?$"#)

    /// Thirty-two letters from a to p, wherever they are — a bare id, a store
    /// link, an old chrome.google.com/webstore link.
    static func id(in text: String) -> String? {
        let range = NSRange(text.startIndex..., in: text)
        guard let match = idExpression.firstMatch(in: text.lowercased(), range: range),
              let found = Range(match.range(at: 1), in: text)
        else {
            return nil
        }
        return text[found].lowercased()
    }

    /// The extension a store page is about: the id in its /detail/ path
    /// and nowhere else — the listing the page shows is that one. Only on
    /// the store itself, over https, with nothing before its host.
    static func storeID(of url: URL) -> String? {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil else {
            return nil
        }
        let host = url.host()?.lowercased() ?? ""
        let expression: NSRegularExpression
        switch host {
        case "chromewebstore.google.com":
            expression = storeDetailExpression
        case "chrome.google.com":
            expression = webstoreDetailExpression
        default:
            return nil
        }
        let path = url.path
        guard let match = expression.firstMatch(in: path, range: NSRange(path.startIndex..., in: path)),
              let found = Range(match.range(at: 1), in: path)
        else {
            return nil
        }
        return String(path[found])
    }

    static func downloadURL(for id: String) -> URL {
        var parts = URLComponents(string: "https://clients2.google.com/service/update2/crx")!
        parts.queryItems = [
            URLQueryItem(name: "response", value: "redirect"),
            URLQueryItem(name: "prodversion", value: chromeVersion),
            URLQueryItem(name: "acceptformat", value: "crx3"),
            URLQueryItem(name: "x", value: "id=\(id)&installsource=ondemand&uc"),
        ]
        return parts.url!
    }

    /// Asking the store whether there is a newer version, as Chrome asks it
    /// (extensions/browser/updater: manifest_fetch_data.cc for `x`,
    /// update_query_params.cc for the rest, the traffic headers from
    /// extension_downloader.cc), the way Chrome's own "Update" button asks:
    /// installsource=ondemand, in the foreground. Asked as a background
    /// check, without it, the store answered `noupdate` for Bitwarden from
    /// 19 Nov 2026, whatever version was named and from Chrome's own update
    /// protocol too, while handing 2026.11.0 to every new install (most
    /// likely a rollout in stages, idea 992). Search has no Update button,
    /// so it asks as one: an update gets what a new install gets. No ping,
    /// brand or language: nothing about the person or their use.
    static func updateCheckRequest(id: String, version: String, base: String = updateBase) -> URLRequest? {
        guard var parts = URLComponents(string: base) else {
            return nil
        }
        #if arch(arm64)
        let arch = "arm64", nacl = "arm"
        #else
        let arch = "x64", nacl = "x86-64"
        #endif
        let query: [(String, String)] = [
            ("response", "updatecheck"),
            ("os", "mac"),
            ("arch", arch),
            ("os_arch", arch == "arm64" ? "arm64" : "x86_64"),
            ("nacl_arch", nacl),
            ("prod", "chromecrx"),
            ("prodchannel", ""),
            ("prodversion", chromeVersion),
            ("acceptformat", "crx3"),
            ("x", "id=\(id)&v=\(version)&installsource=ondemand&installedby=internal&uc"),
        ]
        // x is one parameter holding its own & and =, escaped as Chrome
        // sends it; URLQueryItem would leave them bare.
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+")
        parts.percentEncodedQuery = query.map { name, value in
            name + "=" + (value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
        }.joined(separator: "&")
        guard let url = parts.url else {
            return nil
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 60
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("fg", forHTTPHeaderField: "X-Goog-Update-Interactivity")
        request.setValue(id, forHTTPHeaderField: "X-Goog-Update-AppId")
        request.setValue("chromecrx-\(chromeVersion)", forHTTPHeaderField: "X-Goog-Update-Updater")
        return request
    }

    /// Where updates are asked about; a test run may point it elsewhere
    /// (the bench's ext-check), to see a failed check retried.
    static var updateBase = "https://clients2.google.com/service/update2/crx"

    static func fetch(_ id: String) async throws -> Data {
        var request = URLRequest(url: downloadURL(for: id))
        request.timeoutInterval = 60
        // Not URLSession.shared, which takes no configuration and so could
        // never be proxied: the Web Store would name every extension you add.
        let (data, response) = try await ProxyNetwork.session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw Refused.download(http.statusCode)
        }
        guard !data.isEmpty else {
            throw Refused.empty
        }
        return data
    }

    /// The zip inside a CRX3, once its signature has been checked against
    /// `id`.
    static func verifiedZip(_ crx: Data, id: String) throws -> Data {
        let bytes = [UInt8](crx)
        guard bytes.count > 12, Array(bytes[0..<4]) == Array("Cr24".utf8) else {
            throw Refused.notCrx
        }
        let version = le32(bytes, 4)
        guard version == 3 else {
            throw Refused.notCrx
        }
        let headerSize = Int(le32(bytes, 8))
        guard 12 + headerSize <= bytes.count else {
            throw Refused.notCrx
        }
        let header = Array(bytes[12..<(12 + headerSize)])
        let zip = Data(bytes[(12 + headerSize)...])

        // CrxFileHeader: 2 = sha256_with_rsa proofs, 3 = sha256_with_ecdsa
        // proofs, 10000 = signed_header_data (SignedData: 1 = crx_id).
        let fields = protobuf(header)
        guard let signedHeader = fields.first(where: { $0.0 == 10000 })?.1 else {
            throw Refused.unsignedOrWrong
        }
        guard let crxID = protobuf(signedHeader).first(where: { $0.0 == 1 })?.1,
              letters(crxID) == id
        else {
            throw Refused.unsignedOrWrong
        }

        // What is signed: a fixed prefix, the signed header, and the zip.
        var message = Data("CRX3 SignedData".utf8)
        message.append(0)
        var length = UInt32(signedHeader.count).littleEndian
        message.append(Data(bytes: &length, count: 4))
        message.append(Data(signedHeader))
        message.append(zip)

        // One RSA proof, whose key is the one the id is made from, and whose
        // signature holds over the message. The store adds a proof of its
        // own; that one is fine to hold too but is not the one that counts.
        let proofs = fields.filter { $0.0 == 2 }.map { protobuf($0.1) }
        let owns = proofs.contains { proof in
            guard let key = proof.first(where: { $0.0 == 1 })?.1,
                  let signature = proof.first(where: { $0.0 == 2 })?.1,
                  letters(Array(SHA256.hash(data: Data(key)).prefix(16))) == id
            else {
                return false
            }
            return verify(rsaSPKI: Data(key), signature: Data(signature), message: message)
        }
        guard owns else {
            throw Refused.unsignedOrWrong
        }
        return zip
    }

    /// Unpacks a zip into `folder`, which is replaced whole.
    static func unpack(_ zip: Data, into folder: URL) throws {
        let files = FileManager.default
        let scratch = files.temporaryDirectory.appendingPathComponent("search-crx-\(UUID().uuidString)")
        try files.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: scratch) }
        let archive = scratch.appendingPathComponent("x.zip")
        try zip.write(to: archive)
        let out = scratch.appendingPathComponent("out", isDirectory: true)
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", archive.path, out.path]
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0,
              files.fileExists(atPath: out.appendingPathComponent("manifest.json").path)
        else {
            throw Refused.unpack
        }
        // `ditto` keeps a symbolic link as a link, and the shim is installed
        // by rewriting the pages a package ships: a link among them would
        // have that rewrite land wherever it points. Nothing an extension
        // needs is a link, so one is refused whole.
        let carried = files.enumerator(at: out, includingPropertiesForKeys: [.isSymbolicLinkKey])
        while let item = carried?.nextObject() as? URL {
            guard (try? item.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true
            else {
                throw Refused.unpack
            }
        }
        try? files.removeItem(at: folder)
        try files.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.moveItem(at: out, to: folder)
    }

    // MARK: - pieces

    private static func le32(_ b: [UInt8], _ at: Int) -> UInt32 {
        UInt32(b[at]) | UInt32(b[at + 1]) << 8 | UInt32(b[at + 2]) << 16 | UInt32(b[at + 3]) << 24
    }

    /// The id's letters: each half-byte is a letter from a (0) to p (15).
    static func letters(_ bytes: [UInt8]) -> String {
        String(bytes.flatMap { [$0 >> 4, $0 & 0x0f] }.map { Character(UnicodeScalar(UInt8(97) + $0)) })
    }

    /// Length-delimited fields only, which is all a CRX header holds.
    private static func protobuf(_ b: [UInt8]) -> [(Int, [UInt8])] {
        var out: [(Int, [UInt8])] = []
        var i = 0
        func varint() -> Int? {
            var value = 0, shift = 0
            while i < b.count {
                let byte = Int(b[i])
                i += 1
                value |= (byte & 0x7f) << shift
                if byte & 0x80 == 0 {
                    return value
                }
                shift += 7
                if shift > 56 {
                    return nil
                }
            }
            return nil
        }
        while i < b.count {
            guard let key = varint() else {
                break
            }
            let field = key >> 3, wire = key & 7
            switch wire {
            case 2:
                // Compared without adding: a nine-byte length reads
                // up to 2^63 - 1, and `i + length` trapped rather than
                // refusing it.
                guard let length = varint(), length <= b.count - i else {
                    return out
                }
                out.append((field, Array(b[i..<(i + length)])))
                i += length
            case 0:
                _ = varint()
            case 1:
                i += 8
            case 5:
                i += 4
            default:
                return out
            }
        }
        return out
    }

    /// An RSA public key as Chrome writes it (SubjectPublicKeyInfo DER),
    /// checked against a PKCS#1 v1.5 SHA-256 signature.
    private static func verify(rsaSPKI: Data, signature: Data, message: Data) -> Bool {
        var format = SecExternalFormat.formatOpenSSL
        var type = SecExternalItemType.itemTypePublicKey
        var items: CFArray?
        guard SecItemImport(rsaSPKI as CFData, nil, &format, &type, [], nil, nil, &items) == errSecSuccess,
              let key = (items as? [Any])?.first
        else {
            return false
        }
        return SecKeyVerifySignature(
            key as! SecKey,
            .rsaSignatureMessagePKCS1v15SHA256,
            message as CFData,
            signature as CFData,
            nil
        )
    }
}
