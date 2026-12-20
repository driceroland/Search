import CryptoKit
import Foundation
import Security
import XCTest
@testable import Search

/// The Chrome Web Store package check (Crx.verifiedZip) is all that stops a
/// tampered package, or one passed off under another extension's id, from
/// installing. A CRX3 made here with a key of its own: the real one
/// passes, a changed byte or a different id doesn't, and a header claiming
/// a length past the end is refused rather than crashing the parser.
final class CrxLengthTests: XCTestCase {
    private let zip = Data("PK\u{3}\u{4} a zip, as far as the check cares".utf8)

    /// RSA 2048, as SubjectPublicKeyInfo DER: what Chrome writes in a proof.
    private func key() throws -> (SecKey, [UInt8]) {
        var error: Unmanaged<CFError>?
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: 2048,
        ]
        guard let secret = SecKeyCreateRandomKey(attributes as CFDictionary, &error),
              let open = SecKeyCopyPublicKey(secret),
              let pkcs1 = SecKeyCopyExternalRepresentation(open, &error) as Data?
        else {
            throw XCTSkip("no RSA key: \(String(describing: error))")
        }
        let prefix: [UInt8] = [
            0x30,
            0x82,
            0x01,
            0x22,
            0x30,
            0x0d,
            0x06,
            0x09,
            0x2a,
            0x86,
            0x48,
            0x86,
            0xf7,
            0x0d,
            0x01,
            0x01,
            0x01,
            0x05,
            0x00,
            0x03,
            0x82,
            0x01,
            0x0f,
            0x00,
        ]
        return (secret, prefix + [UInt8](pkcs1))
    }

    private func varint(_ value: Int) -> [UInt8] {
        var value = value, out: [UInt8] = []
        repeat {
            let byte = UInt8(value & 0x7f)
            value >>= 7
            out.append(value == 0 ? byte : byte | 0x80)
        } while value != 0
        return out
    }

    private func field(_ number: Int, _ bytes: [UInt8]) -> [UInt8] {
        varint(number << 3 | 2) + varint(bytes.count) + bytes
    }

    private func id(of spki: [UInt8]) -> String {
        Crx.letters(Array(SHA256.hash(data: Data(spki)).prefix(16)))
    }

    /// A CRX3 for `zip`, signed by `secret`, naming `crxID` as its id.
    private func crx(_ zip: Data, secret: SecKey, spki: [UInt8], crxID: [UInt8]) throws -> Data {
        let signedHeader = field(1, crxID)
        var message = Data("CRX3 SignedData".utf8)
        message.append(0)
        var length = UInt32(signedHeader.count).littleEndian
        message.append(Data(bytes: &length, count: 4))
        message.append(Data(signedHeader))
        message.append(zip)
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(
            secret,
            .rsaSignatureMessagePKCS1v15SHA256,
            message as CFData,
            &error
        ) as Data?
        else {
            throw XCTSkip("no signature: \(String(describing: error))")
        }
        let header = field(2, field(1, spki) + field(2, [UInt8](signature))) + field(10000, signedHeader)
        var size = UInt32(header.count).littleEndian
        var out = Data("Cr24".utf8)
        var version = UInt32(3).littleEndian
        out.append(Data(bytes: &version, count: 4))
        out.append(Data(bytes: &size, count: 4))
        out.append(Data(header))
        out.append(zip)
        return out
    }

    /// What the check said, in its words: Refused isn't Equatable.
    private func refusal(_ body: () throws -> Data) -> String? {
        do {
            _ = try body()
            return nil
        } catch {
            return (error as? Crx.Refused)?.errorDescription ?? "\(error)"
        }
    }

    private let wrong = Crx.Refused.unsignedOrWrong.errorDescription

    func testTheSignedPackagePasses() throws {
        let (secret, spki) = try key()
        let crxID = Array(SHA256.hash(data: Data(spki)).prefix(16))
        let package = try crx(zip, secret: secret, spki: spki, crxID: crxID)
        XCTAssertEqual(try Crx.verifiedZip(package, id: id(of: spki)), zip)
    }

    func testAChangedByteInTheZipIsRefused() throws {
        let (secret, spki) = try key()
        let crxID = Array(SHA256.hash(data: Data(spki)).prefix(16))
        var package = try crx(zip, secret: secret, spki: spki, crxID: crxID)
        package[package.count - 1] ^= 0x01
        XCTAssertEqual(refusal { try Crx.verifiedZip(package, id: id(of: spki)) }, wrong)
    }

    func testAnotherExtensionsIdIsRefused() throws {
        let (secret, spki) = try key()
        let crxID = Array(SHA256.hash(data: Data(spki)).prefix(16))
        let package = try crx(zip, secret: secret, spki: spki, crxID: crxID)
        let other = String(repeating: "a", count: 32)
        XCTAssertEqual(refusal { try Crx.verifiedZip(package, id: other) }, wrong)
        // Signed honestly by its own key, but claiming another's id.
        let (thief, thiefKey) = try key()
        let passedOff = try crx(zip, secret: thief, spki: thiefKey, crxID: crxID)
        XCTAssertEqual(refusal { try Crx.verifiedZip(passedOff, id: id(of: spki)) }, wrong)
    }

    /// A length past the end: a plain one, and one of nine bytes near 2^63,
    /// which trapped on `i + length`. Refused, not a crash.
    func testALengthPastTheEndIsRefused() {
        for length in [varint(4_000), [UInt8](repeating: 0xff, count: 8) + [0x7f]] {
            let header: [UInt8] = varint(10000 << 3 | 2) + length + [1, 2, 3]
            var size = UInt32(header.count).littleEndian
            var version = UInt32(3).littleEndian
            var package = Data("Cr24".utf8)
            package.append(Data(bytes: &version, count: 4))
            package.append(Data(bytes: &size, count: 4))
            package.append(Data(header))
            XCTAssertNotNil(refusal { try Crx.verifiedZip(package, id: String(repeating: "a", count: 32)) })
        }
    }
}
