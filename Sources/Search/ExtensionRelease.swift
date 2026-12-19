import Foundation

// Extensions shipped straight by their author on GitHub Releases when the
// Chrome Web Store no longer carries them (such as Manifest V2 uBlock Origin).
//
// Each release asset is a signed .crx: checked with Crx.verifiedZip against a
// pinned public-key id before unpacking, so a compromised release tag or mirror
// with a different key is refused before a byte reaches WebKit.

enum ExtensionRelease {
    struct Spec: Equatable, Sendable {
        let id: String
        let repo: String
        let name: String
        let expectedManifestVersion: Int
        let assetSuffix: String
        let apiURL: URL

        static let uBlockOrigin = Spec(
            id: "fkgkibajhfbepljeaefdnfnegdcjomkh",
            repo: "gorhill/uBlock",
            name: "uBlock Origin",
            expectedManifestVersion: 2,
            assetSuffix: ".chromium.crx",
            apiURL: URL(string: "https://api.github.com/repos/gorhill/uBlock/releases/latest")!
        )
    }

    static let uBlockOrigin = Spec.uBlockOrigin

    /// Extra release specs registered strictly during unit tests (`tearDown` clears).
    nonisolated(unsafe) static var testSpecs: [Spec] = []

    static func spec(for repo: String, id: String) -> Spec? {
        guard repo == uBlockOrigin.repo else { return nil }
        if id == uBlockOrigin.id { return uBlockOrigin }
        return Store.testing ? testSpecs.first { $0.repo == repo && $0.id == id } : nil
    }

    struct Latest: Equatable, Sendable {
        let version: String
        let downloadURL: URL
        let assetName: String
    }

    enum Refused: LocalizedError, Equatable {
        case download(Int), notFound, untrustedURL, tooLarge, wrongExtension

        var errorDescription: String? {
            switch self {
            case .download(let code): return "GitHub answered \(code)"
            case .notFound: return "No signed release package was found on GitHub"
            case .untrustedURL: return "The release download address wasn't trusted"
            case .tooLarge: return "The release package is larger than Search allows"
            case .wrongExtension: return "The release package didn't contain the expected extension"
            }
        }
    }

    static let maxBytes = 32 * 1024 * 1024
    static let trustedHosts: Set<String> = [
        "github.com",
        "objects.githubusercontent.com",
        "release-assets.githubusercontent.com",
    ]

    /// Only HTTPS URLs on GitHub's own release and asset-CDN hosts, with no
    /// embedded userinfo.
    static func isTrustedDownloadURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              url.user == nil, url.password == nil,
              let host = url.host()?.lowercased(),
              trustedHosts.contains(host)
        else { return false }
        return true
    }

    static func parseLatest(_ data: Data, spec: Spec) throws -> Latest {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (object["draft"] as? Bool) != true,
              (object["prerelease"] as? Bool) != true,
              let tag = (object["tag_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !tag.isEmpty,
              let assets = object["assets"] as? [[String: Any]]
        else { throw Refused.notFound }

        let preferredName = "uBlock0_\(tag)\(spec.assetSuffix)"
        let candidates = assets.filter { asset in
            guard let name = asset["name"] as? String else { return false }
            return name.hasSuffix(spec.assetSuffix)
        }
        guard let chosen = candidates.first(where: { ($0["name"] as? String) == preferredName }) ?? candidates.first,
              let assetName = chosen["name"] as? String,
              let rawURL = chosen["browser_download_url"] as? String
        else { throw Refused.notFound }

        guard let url = URL(string: rawURL), isTrustedDownloadURL(url) else {
            throw Refused.untrustedURL
        }
        return Latest(version: tag, downloadURL: url, assetName: assetName)
    }

    static func latest(_ spec: Spec) async throws -> Latest {
        var request = URLRequest(url: spec.apiURL)
        request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Search", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await ProxyNetwork.session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw Refused.download(http.statusCode)
        }
        return try parseLatest(data, spec: spec)
    }

    static func fetch(_ url: URL) async throws -> Data {
        guard isTrustedDownloadURL(url) else { throw Refused.untrustedURL }
        var request = URLRequest(url: url)
        request.timeoutInterval = 60
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Search", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await ProxyNetwork.session.data(for: request)
        if let http = response as? HTTPURLResponse {
            guard (200..<300).contains(http.statusCode) else { throw Refused.download(http.statusCode) }
            if let finalURL = http.url, !isTrustedDownloadURL(finalURL) {
                throw Refused.untrustedURL
            }
        }
        guard !data.isEmpty else { throw Refused.notFound }
        guard data.count <= maxBytes else { throw Refused.tooLarge }
        return data
    }

    /// Only moves forward across dot-separated integer versions (e.g. 1.77.10 > 1.77.4).
    /// Refuses equal, older, or malformed versions so a signed older release marked
    /// latest cannot downgrade an installed extension.
    static func isNewer(_ candidate: String, than installed: String) -> Bool {
        guard let next = numericParts(candidate), let current = numericParts(installed) else { return false }
        let count = max(next.count, current.count)
        for index in 0..<count {
            let lhs = index < next.count ? next[index] : 0
            let rhs = index < current.count ? current[index] : 0
            if lhs != rhs { return lhs > rhs }
        }
        return false
    }

    private static func numericParts(_ version: String) -> [Int]? {
        var trimmed = version.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") { trimmed.removeFirst() }
        guard !trimmed.isEmpty else { return nil }
        let raw = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        var numbers: [Int] = []
        numbers.reserveCapacity(raw.count)
        for part in raw {
            guard !part.isEmpty, part.allSatisfy(\.isASCII), part.allSatisfy(\.isWholeNumber),
                  let number = Int(part)
            else { return nil }
            numbers.append(number)
        }
        return numbers
    }

    static func validateManifest(in folder: URL, spec: Spec) throws {
        let data = try Data(contentsOf: folder.appendingPathComponent("manifest.json"))
        guard let manifest = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              manifest["manifest_version"] as? Int == spec.expectedManifestVersion,
              manifest["name"] as? String == spec.name
        else { throw Refused.wrongExtension }
    }
}
