import CryptoKit
import XCTest
@testable import Search

/// The ML-DSA-65 signature on the update feed (idea 1722), checked on top of
/// its Developer ID signature: a valid one passes, a bad one is refused, a
/// missing one passes for now, and the check is skipped with no key embedded
/// or before macOS 26. Every key here is a throwaway made by the test.
final class UpdaterPostQuantumTests: XCTestCase {
    private let feed = Data(#"{"version":"9.9","build":9999,"url":"https://officecommun.com/search/Search.zip"}"#.utf8)
    private var folder: URL!

    override func setUpWithError() throws {
        guard #available(macOS 26, *) else { throw XCTSkip("ML-DSA needs macOS 26") }
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("pq-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }

    @available(macOS 26, *)
    private func keyPair() throws -> (MLDSA65.PrivateKey, String) {
        let key = try MLDSA65.PrivateKey()
        return (key, key.publicKey.rawRepresentation.base64EncodedString())
    }

    @available(macOS 26, *)
    private func sign(_ data: Data, with key: MLDSA65.PrivateKey) throws -> Data {
        try key.signature(for: data, context: Updater.postQuantumContext)
    }

    /// Writes the feed and, when given, its signature as build.sh packs them.
    private func unpacked(_ data: Data, signature: Data?) throws -> URL {
        let file = folder.appendingPathComponent("appcast.json")
        try data.write(to: file)
        if let signature { try signature.write(to: folder.appendingPathComponent(Updater.postQuantumFile)) }
        return file
    }

    func testAValidSignaturePasses() throws {
        guard #available(macOS 26, *) else { return }
        let (key, pub) = try keyPair()
        let file = try unpacked(feed, signature: try sign(feed, with: key))
        XCTAssertEqual(Updater.postQuantum(feed, signatureBeside: file, key: pub, supported: true), .valid)
        XCTAssertTrue(Updater.PostQuantum.valid.passes)
    }

    func testATamperedFeedIsRefused() throws {
        guard #available(macOS 26, *) else { return }
        let (key, pub) = try keyPair()
        let signature = try sign(feed, with: key)
        var tampered = feed
        tampered.replaceSubrange(tampered.range(of: Data("9999".utf8))!, with: Data("9998".utf8))
        let file = try unpacked(tampered, signature: signature)
        let verdict = Updater.postQuantum(tampered, signatureBeside: file, key: pub, supported: true)
        XCTAssertEqual(verdict, .invalid)
        XCTAssertFalse(verdict.passes)
    }

    func testASignatureFromAnotherKeyIsRefused() throws {
        guard #available(macOS 26, *) else { return }
        let (stranger, _) = try keyPair()
        let (_, pub) = try keyPair()
        let file = try unpacked(feed, signature: try sign(feed, with: stranger))
        XCTAssertEqual(Updater.postQuantum(feed, signatureBeside: file, key: pub, supported: true), .invalid)
    }

    func testASignatureWithoutTheFeedsContextIsRefused() throws {
        guard #available(macOS 26, *) else { return }
        let (key, pub) = try keyPair()
        XCTAssertEqual(Updater.postQuantum(feed, signature: try key.signature(for: feed), key: pub, supported: true), .invalid)
    }

    func testGarbageOrALinkInPlaceOfTheSignatureIsRefused() throws {
        guard #available(macOS 26, *) else { return }
        let (key, pub) = try keyPair()
        var file = try unpacked(feed, signature: Data("nonsense".utf8))
        XCTAssertEqual(Updater.postQuantum(feed, signatureBeside: file, key: pub, supported: true), .invalid)

        // A link to a real signature elsewhere is not a signature beside the feed.
        let elsewhere = folder.appendingPathComponent("elsewhere.sig")
        try sign(feed, with: key).write(to: elsewhere)
        try FileManager.default.removeItem(at: folder.appendingPathComponent(Updater.postQuantumFile))
        file = try unpacked(feed, signature: nil)
        try FileManager.default.createSymbolicLink(
            at: folder.appendingPathComponent(Updater.postQuantumFile), withDestinationURL: elsewhere)
        XCTAssertEqual(Updater.postQuantum(feed, signatureBeside: file, key: pub, supported: true), .invalid)
    }

    func testAMissingSignatureStillPassesForNow() throws {
        guard #available(macOS 26, *) else { return }
        let (_, pub) = try keyPair()
        let file = try unpacked(feed, signature: nil)
        let verdict = Updater.postQuantum(feed, signatureBeside: file, key: pub, supported: true)
        XCTAssertEqual(verdict, .unsigned)
        XCTAssertTrue(verdict.passes, "require later: a feed with no signature passes until then")
    }

    func testBeforeMacOS26TheCheckIsSkipped() throws {
        guard #available(macOS 26, *) else { return }
        let (key, pub) = try keyPair()
        var tampered = feed
        tampered.append(0x20)
        let file = try unpacked(tampered, signature: try sign(feed, with: key))
        let verdict = Updater.postQuantum(tampered, signatureBeside: file, key: pub, supported: false)
        XCTAssertEqual(verdict, .unsupported)
        XCTAssertTrue(verdict.passes, "macOS 14–15 rely on the Developer ID signature alone")
    }

    func testWithNoKeyEmbeddedTheCheckIsSkipped() throws {
        guard #available(macOS 26, *) else { return }
        let (key, _) = try keyPair()
        let file = try unpacked(feed, signature: Data("nonsense".utf8))
        XCTAssertEqual(Updater.postQuantum(feed, signatureBeside: file, key: "", supported: true), .noKey)
        XCTAssertEqual(Updater.postQuantum(feed, signature: try sign(feed, with: key), key: "", supported: true), .noKey)
        XCTAssertTrue(Updater.PostQuantum.noKey.passes)
    }

    func testAnUnreadableEmbeddedKeyRefusesRatherThanSkips() throws {
        guard #available(macOS 26, *) else { return }
        let (key, _) = try keyPair()
        XCTAssertEqual(Updater.postQuantum(feed, signature: try sign(feed, with: key), key: "not-a-key", supported: true), .invalid)
    }

    func testTheShippedDefaultsAreThisMacsAndTheSourcesKey() {
        // On the Macs the tests run on (26+), the check is on; the key is
        // whatever Updater.swift carries (empty until scripts/mldsa-keygen).
        XCTAssertTrue(Updater.postQuantumSupported)
        if Updater.postQuantumKey.isEmpty {
            XCTAssertEqual(Updater.postQuantum(feed, signature: Data("x".utf8)), .noKey)
        } else {
            XCTAssertEqual(Data(base64Encoded: Updater.postQuantumKey)?.count, 1952, "ML-DSA-65 public key, raw")
        }
    }

    // MARK: The backup key (21 Dec 2026)

    func testASignatureFromTheBackupKeyPasses() throws {
        guard #available(macOS 26, *) else { return }
        let (_, pub) = try keyPair()
        let (spare, backup) = try keyPair()
        let file = try unpacked(feed, signature: try sign(feed, with: spare))
        XCTAssertEqual(Updater.postQuantum(feed, signatureBeside: file, key: pub, backup: backup, supported: true), .valid)
    }

    func testTheBackupKeyLetsNoOtherSignatureThrough() throws {
        guard #available(macOS 26, *) else { return }
        let (_, pub) = try keyPair()
        let (_, backup) = try keyPair()
        let (stranger, _) = try keyPair()
        let file = try unpacked(feed, signature: try sign(feed, with: stranger))
        XCTAssertEqual(Updater.postQuantum(feed, signatureBeside: file, key: pub, backup: backup, supported: true), .invalid)
        XCTAssertEqual(Updater.postQuantum(feed, signature: try sign(feed, with: stranger), key: pub, backup: "", supported: true), .invalid)
        XCTAssertEqual(Updater.postQuantum(feed, signature: try sign(feed, with: stranger), key: pub, backup: "not-a-key", supported: true), .invalid)
    }

    func testABackupKeyDoesNotPassATamperedFeed() throws {
        guard #available(macOS 26, *) else { return }
        let (_, pub) = try keyPair()
        let (spare, backup) = try keyPair()
        let signature = try sign(feed, with: spare)
        var tampered = feed
        tampered.replaceSubrange(tampered.range(of: Data("9999".utf8))!, with: Data("9998".utf8))
        XCTAssertEqual(Updater.postQuantum(tampered, signature: signature, key: pub, backup: backup, supported: true), .invalid)
    }

    func testAnUnreadablePrimaryKeyStillRefusesEvenWithABackup() throws {
        guard #available(macOS 26, *) else { return }
        let (spare, backup) = try keyPair()
        XCTAssertEqual(Updater.postQuantum(feed, signature: try sign(feed, with: spare), key: "not-a-key", backup: backup, supported: true), .invalid)
    }

    func testTheShippedKeysAreTwoDifferentKeys() {
        XCTAssertEqual(Data(base64Encoded: Updater.postQuantumBackupKey)?.count, 1952)
        XCTAssertNotEqual(Updater.postQuantumKey, Updater.postQuantumBackupKey)
    }
}
