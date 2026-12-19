import CryptoKit
import Foundation
import Security
import XCTest
@testable import Search

@available(macOS 15.4, *)
@MainActor
final class ExtensionReleaseTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() {
        ExtensionRelease.testSpecs = []
        ReleaseMockProtocol.handler = nil
        URLProtocol.unregisterClass(ReleaseMockProtocol.self)
        ProxyNetwork.testProtocols = []
        super.tearDown()
    }

    // MARK: - Unit checks

    func testIsTrustedDownloadURLRejectsSpoofs() {
        XCTAssertTrue(ExtensionRelease.isTrustedDownloadURL(URL(string: "https://github.com/gorhill/uBlock/releases/download/1.77.4/uBlock0_1.77.4.chromium.crx")!))
        XCTAssertTrue(ExtensionRelease.isTrustedDownloadURL(URL(string: "https://objects.githubusercontent.com/github-production-release-asset-2e65be/x")!))
        XCTAssertTrue(ExtensionRelease.isTrustedDownloadURL(URL(string: "https://release-assets.githubusercontent.com/github-production-release-asset/x")!))

        XCTAssertFalse(ExtensionRelease.isTrustedDownloadURL(URL(string: "http://github.com/gorhill/uBlock/releases/download/1.77.4/a.crx")!))
        XCTAssertFalse(ExtensionRelease.isTrustedDownloadURL(URL(string: "https://github.com.evil.example/a.crx")!))
        XCTAssertFalse(ExtensionRelease.isTrustedDownloadURL(URL(string: "https://user@github.com/a.crx")!))
        XCTAssertFalse(ExtensionRelease.isTrustedDownloadURL(URL(string: "https://user:pass@objects.githubusercontent.com/a.crx")!))
        XCTAssertFalse(ExtensionRelease.isTrustedDownloadURL(URL(string: "file:///tmp/uBlock0.crx")!))
    }

    func testParseLatestSelectsChromiumCrxAndRejectsUnsafeReleases() throws {
        let spec = ExtensionRelease.uBlockOrigin
        let validJSON = Data("""
        {
          "tag_name": "1.77.4",
          "draft": false,
          "prerelease": false,
          "assets": [
            {"name": "uBlock0_1.77.4.chromium.zip", "browser_download_url": "https://github.com/gorhill/uBlock/releases/download/1.77.4/uBlock0_1.77.4.chromium.zip"},
            {"name": "uBlock0_1.77.4.extra.chromium.crx", "browser_download_url": "https://github.com/gorhill/uBlock/releases/download/1.77.4/uBlock0_1.77.4.extra.chromium.crx"},
            {"name": "uBlock0_1.77.4.chromium.crx", "browser_download_url": "https://github.com/gorhill/uBlock/releases/download/1.77.4/uBlock0_1.77.4.chromium.crx"}
          ]
        }
        """.utf8)
        let latest = try ExtensionRelease.parseLatest(validJSON, spec: spec)
        XCTAssertEqual(latest.version, "1.77.4")
        XCTAssertEqual(latest.assetName, "uBlock0_1.77.4.chromium.crx")
        XCTAssertEqual(latest.downloadURL.absoluteString, "https://github.com/gorhill/uBlock/releases/download/1.77.4/uBlock0_1.77.4.chromium.crx")

        let draftJSON = Data("""
        {"tag_name": "1.77.5", "draft": true, "prerelease": false, "assets": [{"name": "uBlock0_1.77.5.chromium.crx", "browser_download_url": "https://github.com/gorhill/uBlock/releases/download/1.77.5/uBlock0_1.77.5.chromium.crx"}]}
        """.utf8)
        XCTAssertThrowsError(try ExtensionRelease.parseLatest(draftJSON, spec: spec))

        let preJSON = Data("""
        {"tag_name": "1.77.5b1", "draft": false, "prerelease": true, "assets": [{"name": "uBlock0_1.77.5b1.chromium.crx", "browser_download_url": "https://github.com/gorhill/uBlock/releases/download/1.77.5b1/uBlock0_1.77.5b1.chromium.crx"}]}
        """.utf8)
        XCTAssertThrowsError(try ExtensionRelease.parseLatest(preJSON, spec: spec))

        let untrustedAsset = Data("""
        {"tag_name": "1.77.4", "draft": false, "prerelease": false, "assets": [{"name": "uBlock0_1.77.4.chromium.crx", "browser_download_url": "https://evil.example/uBlock0_1.77.4.chromium.crx"}]}
        """.utf8)
        XCTAssertThrowsError(try ExtensionRelease.parseLatest(untrustedAsset, spec: spec)) { error in
            XCTAssertEqual(error as? ExtensionRelease.Refused, .untrustedURL)
        }

        let noCrx = Data("""
        {"tag_name": "1.77.4", "draft": false, "prerelease": false, "assets": [{"name": "uBlock0_1.77.4.chromium.zip", "browser_download_url": "https://github.com/gorhill/uBlock/releases/download/1.77.4/uBlock0_1.77.4.chromium.zip"}]}
        """.utf8)
        XCTAssertThrowsError(try ExtensionRelease.parseLatest(noCrx, spec: spec)) { error in
            XCTAssertEqual(error as? ExtensionRelease.Refused, .notFound)
        }
    }

    func testInstalledCodablePreservesReleaseSourceAndBackCompat() throws {
        let legacyJSON = Data("""
        {"id":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","name":"Old","version":"1.0","enabled":true,"fromStore":true,"permissions":["tabs"]}
        """.utf8)
        let legacy = try JSONDecoder().decode(Installed.self, from: legacyJSON)
        XCTAssertNil(legacy.fromRelease)
        XCTAssertTrue(legacy.isAutoUpdated)

        let releaseItem = Installed(
            id: ExtensionRelease.uBlockOrigin.id,
            name: "uBlock Origin",
            version: "1.77.4",
            enabled: true,
            fromStore: false,
            permissions: ["tabs"],
            fromRelease: "gorhill/uBlock"
        )
        let encoded = try JSONEncoder().encode(releaseItem)
        let decoded = try JSONDecoder().decode(Installed.self, from: encoded)
        XCTAssertEqual(decoded.fromRelease, "gorhill/uBlock")
        XCTAssertFalse(decoded.fromStore)
        XCTAssertTrue(decoded.isAutoUpdated)
        XCTAssertTrue(decoded.sourceKeepsID)
    }

    func testIsNewerOnlyMovesForward() {
        XCTAssertTrue(ExtensionRelease.isNewer("1.77.5", than: "1.77.4"))
        XCTAssertTrue(ExtensionRelease.isNewer("1.77.10", than: "1.77.4"))
        XCTAssertTrue(ExtensionRelease.isNewer("1.77.4.1", than: "1.77.4"))
        XCTAssertTrue(ExtensionRelease.isNewer("v1.78.0", than: "1.77.4"))

        XCTAssertFalse(ExtensionRelease.isNewer("1.77.4", than: "1.77.4"))
        XCTAssertFalse(ExtensionRelease.isNewer("1.77.4.0", than: "1.77.4"))
        XCTAssertFalse(ExtensionRelease.isNewer("1.77.2", than: "1.77.4"))
        XCTAssertFalse(ExtensionRelease.isNewer("1.76.99", than: "1.77.4"))
        XCTAssertFalse(ExtensionRelease.isNewer("1.77.5b1", than: "1.77.4"))
        XCTAssertFalse(ExtensionRelease.isNewer("", than: "1.77.4"))
    }

    func testValidateManifestRequiresExpectedNameAndVersion() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("search-rel-manifest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        try Data(#"{"manifest_version": 2, "name": "uBlock Origin", "version": "1.77.4"}"#.utf8)
            .write(to: dir.appendingPathComponent("manifest.json"))
        XCTAssertNoThrow(try ExtensionRelease.validateManifest(in: dir, spec: .uBlockOrigin))

        try Data(#"{"manifest_version": 3, "name": "uBlock Origin", "version": "1.77.4"}"#.utf8)
            .write(to: dir.appendingPathComponent("manifest.json"))
        XCTAssertThrowsError(try ExtensionRelease.validateManifest(in: dir, spec: .uBlockOrigin))

        try Data(#"{"manifest_version": 2, "name": "Other Extension", "version": "1.77.4"}"#.utf8)
            .write(to: dir.appendingPathComponent("manifest.json"))
        XCTAssertThrowsError(try ExtensionRelease.validateManifest(in: dir, spec: .uBlockOrigin))
    }

    // MARK: - End-to-end signed install, update, and permission hold

    func testInstallAndAutoUpdateFromReleaseAndHoldPermissionExpansion() async throws {
        _ = NSApplication.shared
        let (secret, spki) = try makeKeyPair()
        let rawID = Array(SHA256.hash(data: Data(spki)).prefix(16))
        let extID = Crx.letters(rawID)
        let spec = ExtensionRelease.Spec(
            id: extID,
            repo: "gorhill/uBlock",
            name: "uBlock Origin",
            expectedManifestVersion: 2,
            assetSuffix: ".chromium.crx",
            apiURL: URL(string: "https://api.github.com/repos/gorhill/uBlock/releases/latest")!
        )
        ExtensionRelease.testSpecs = [spec]

        let extensions = Extensions.shared
        if extensions.installed.contains(where: { $0.id == extID }) { extensions.remove(extID) }
        defer { extensions.remove(extID) }

        let crxV1 = try makeSignedExtensionCRX(version: "1.0.0", name: "uBlock Origin", permissions: ["storage"], secret: secret, spki: spki, crxID: rawID)
        let crxV2 = try makeSignedExtensionCRX(version: "1.0.1", name: "uBlock Origin", permissions: ["storage"], secret: secret, spki: spki, crxID: rawID)
        let crxV3Expanded = try makeSignedExtensionCRX(version: "1.0.2", name: "uBlock Origin", permissions: ["storage", "history"], secret: secret, spki: spki, crxID: rawID)

        var currentTag = "1.0.0"
        var currentAssetURL = "https://objects.githubusercontent.com/test/uBlock0_1.0.0.chromium.crx"
        var currentPayload = crxV1

        URLProtocol.registerClass(ReleaseMockProtocol.self)
        ProxyNetwork.testProtocols = [ReleaseMockProtocol.self]
        ReleaseMockProtocol.handler = { request in
            guard let url = request.url else { return (404, Data()) }
            if url.host == "api.github.com" {
                let json = Data("""
                {
                  "tag_name": "\(currentTag)",
                  "draft": false,
                  "prerelease": false,
                  "assets": [
                    {"name": "uBlock0_\(currentTag).chromium.crx", "browser_download_url": "\(currentAssetURL)"}
                  ]
                }
                """.utf8)
                return (200, json)
            }
            if url.absoluteString == currentAssetURL {
                return (200, currentPayload)
            }
            return (404, Data())
        }

        // First refuse a tampered CRX payload: nothing should be installed.
        var tampered = crxV1
        tampered[tampered.count - 1] ^= 0xff
        currentPayload = tampered
        await extensions.installRelease(spec, confirm: false)
        XCTAssertFalse(extensions.installed.contains(where: { $0.id == extID }))

        // Valid signed CRX installs cleanly as a GitHub-released extension.
        currentPayload = crxV1
        await extensions.installRelease(spec, confirm: false)
        let installedV1 = try XCTUnwrap(extensions.installed.first(where: { $0.id == extID }))
        XCTAssertEqual(installedV1.version, "1.0.0")
        XCTAssertEqual(installedV1.fromRelease, "gorhill/uBlock")
        XCTAssertFalse(installedV1.fromStore)
        XCTAssertTrue(installedV1.isAutoUpdated)
        XCTAssertNil(installedV1.heldUpdate)

        // Same-permission update 1.0.1 swaps in automatically.
        currentTag = "1.0.1"
        currentAssetURL = "https://objects.githubusercontent.com/test/uBlock0_1.0.1.chromium.crx"
        currentPayload = crxV2
        let updated = await extensions.update(installedV1)
        XCTAssertTrue(updated)
        let installedV2 = try XCTUnwrap(extensions.installed.first(where: { $0.id == extID }))
        XCTAssertEqual(installedV2.version, "1.0.1")
        XCTAssertNil(installedV2.heldUpdate)

        // Signed older release marked latest (1.0.0 < 1.0.1) is refused.
        currentTag = "1.0.0"
        currentAssetURL = "https://objects.githubusercontent.com/test/uBlock0_1.0.0.chromium.crx"
        currentPayload = crxV1
        let downgradedTag = await extensions.update(installedV2)
        XCTAssertTrue(downgradedTag)
        XCTAssertEqual(extensions.installed.first(where: { $0.id == extID })?.version, "1.0.1")
        XCTAssertNil(extensions.installed.first(where: { $0.id == extID })?.heldUpdate)

        // Even if the release tag claims a newer version, a manifest carrying an
        // equal or older version (1.0.0 < 1.0.1) is refused rather than swapped.
        currentTag = "1.0.2"
        currentAssetURL = "https://objects.githubusercontent.com/test/uBlock0_1.0.2-fake.chromium.crx"
        currentPayload = crxV1
        let downgradedManifest = await extensions.update(installedV2)
        XCTAssertTrue(downgradedManifest)
        XCTAssertEqual(extensions.installed.first(where: { $0.id == extID })?.version, "1.0.1")
        XCTAssertNil(extensions.installed.first(where: { $0.id == extID })?.heldUpdate)

        // Permission-expanding update 1.0.2 is held rather than applied silently.
        currentTag = "1.0.2"
        currentAssetURL = "https://objects.githubusercontent.com/test/uBlock0_1.0.2.chromium.crx"
        currentPayload = crxV3Expanded
        let heldResult = await extensions.update(installedV2)
        XCTAssertTrue(heldResult)
        let afterHold = try XCTUnwrap(extensions.installed.first(where: { $0.id == extID }))
        XCTAssertEqual(afterHold.version, "1.0.1")
        XCTAssertEqual(afterHold.heldUpdate, "1.0.2")
    }

    // MARK: - CRX3 builder helpers

    private func makeKeyPair() throws -> (SecKey, [UInt8]) {
        var error: Unmanaged<CFError>?
        let attributes: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits as String: 2048]
        guard let secret = SecKeyCreateRandomKey(attributes as CFDictionary, &error),
              let open = SecKeyCopyPublicKey(secret),
              let pkcs1 = SecKeyCopyExternalRepresentation(open, &error) as Data?
        else { throw XCTSkip("no RSA key: \(String(describing: error))") }
        let prefix: [UInt8] = [0x30, 0x82, 0x01, 0x22, 0x30, 0x0d, 0x06, 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d,
                               0x01, 0x01, 0x01, 0x05, 0x00, 0x03, 0x82, 0x01, 0x0f, 0x00]
        return (secret, prefix + [UInt8](pkcs1))
    }

    private func makeSignedExtensionCRX(version: String, name: String, permissions: [String], secret: SecKey, spki: [UInt8], crxID: [UInt8]) throws -> Data {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("search-crx-src-\(UUID().uuidString)")
        let zipURL = FileManager.default.temporaryDirectory.appendingPathComponent("search-crx-zip-\(UUID().uuidString).zip")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.removeItem(at: zipURL)
        }
        let manifest: [String: Any] = [
            "manifest_version": 2,
            "name": name,
            "version": version,
            "permissions": permissions,
            "background": ["page": "background.html"],
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: dir.appendingPathComponent("manifest.json"))
        try Data("<!doctype html>".utf8).write(to: dir.appendingPathComponent("background.html"))

        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--norsrc", dir.path, zipURL.path]
        try ditto.run()
        ditto.waitUntilExit()
        XCTAssertEqual(ditto.terminationStatus, 0)
        let zip = try Data(contentsOf: zipURL)

        func varint(_ value: Int) -> [UInt8] {
            var value = value, out: [UInt8] = []
            repeat {
                let byte = UInt8(value & 0x7f)
                value >>= 7
                out.append(value == 0 ? byte : byte | 0x80)
            } while value != 0
            return out
        }
        func field(_ number: Int, _ bytes: [UInt8]) -> [UInt8] {
            varint(number << 3 | 2) + varint(bytes.count) + bytes
        }

        let signedHeader = field(1, crxID)
        var message = Data("CRX3 SignedData".utf8)
        message.append(0)
        var length = UInt32(signedHeader.count).littleEndian
        message.append(Data(bytes: &length, count: 4))
        message.append(Data(signedHeader))
        message.append(zip)
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(secret, .rsaSignatureMessagePKCS1v15SHA256, message as CFData, &error) as Data?
        else { throw XCTSkip("no signature: \(String(describing: error))") }
        let header = field(2, field(1, spki) + field(2, [UInt8](signature))) + field(10000, signedHeader)
        var size = UInt32(header.count).littleEndian
        var out = Data("Cr24".utf8)
        var crxVersion = UInt32(3).littleEndian
        out.append(Data(bytes: &crxVersion, count: 4))
        out.append(Data(bytes: &size, count: 4))
        out.append(Data(header))
        out.append(zip)
        return out
    }
}

private final class ReleaseMockProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) -> (Int, Data))?
    override class func canInit(with request: URLRequest) -> Bool {
        guard let host = request.url?.host else { return false }
        return host == "api.github.com" || host == "objects.githubusercontent.com"
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let (code, data) = Self.handler?(request) ?? (500, Data())
        let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
