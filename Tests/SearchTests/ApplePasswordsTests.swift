import AppKit
import CryptoKit
import Foundation
import WebKit
import XCTest
@testable import Search

/// Apple Passwords (idea 260): the protocol pieces against synthetic vectors,
/// and the client's whole flow against made-up helpers — one in memory, one
/// a real process over a pipe. Apple's own helper is never run, no real code,
/// password or account is used, and nothing is written to a keychain.
@MainActor
final class ApplePasswordsTests: XCTestCase {
    private struct Vectors: Decodable {
        struct SRP: Decodable {
            let base64: Bool
            let pin, TID, a, I, salt, B, m0A, M, HAMK, channel: String
            let requestPlain, requestIV, requestSDATA, replyPlain, replySDATA: String
        }
        struct PowMod: Decodable { let base, exp, out: String }
        let srp: [SRP]
        let powmods: [PowMod]
    }

    private var vectors: Vectors {
        try! JSONDecoder().decode(Vectors.self, from: Data(ApplePasswordsVectors.json.utf8))
    }

    private func bytes(_ hex: String) -> [UInt8] { [UInt8](Data(hexString: hex)!) }

    // MARK: - numbers

    /// A company's own page: a name with no dot, an address, a port of its
    /// own are asked about and offered like any other site. Plain http never.
    func testAnIntranetsPageIsOfferedItsAccounts() {
        for (page, kept) in [("https://vault/unlock", "vault"), ("https://vault:8443/unlock", "vault"),
                             ("https://10.0.0.12:8443/", "10.0.0.12"), ("https://vault.corp.example/", "vault.corp.example"),
                             ("https://vault.firma.local/", "vault.firma.local")] {
            let host = ApplePasswords.offers(on: URL(string: page), privateTab: false)
            XCTAssertEqual(host, kept, page)
            let found = [AppleLogin(user: "someone", sites: [kept])]
            XCTAssertEqual(ApplePasswords.offered(found, to: host ?? "", besides: []), found, page)
        }
        XCTAssertNil(ApplePasswords.offers(on: URL(string: "http://vault/unlock"), privateTab: false))
        XCTAssertNil(ApplePasswords.offers(on: URL(string: "https://vault/unlock"), privateTab: true))
    }

    func testGroupIsRFC5054() {
        XCTAssertEqual(SRPClient.group.bitLength, 3072)
        XCTAssertEqual(SRPClient.group.bytes.count, 384)
        XCTAssertEqual(Data(SRPClient.group.bytes.prefix(8)).hexString, "ffffffffffffffff")
        XCTAssertEqual(Data(SRPClient.group.bytes.suffix(8)).hexString, "ffffffffffffffff")
    }

    func testPowersMatchReference() {
        for vector in vectors.powmods {
            let out = SRPClient.modulus.power(SRPNumber(bytes: bytes(vector.base)), SRPNumber(bytes: bytes(vector.exp)))
            XCTAssertEqual(Data(out.bytes).hexString, vector.out)
        }
    }

    func testArithmetic() {
        let a = SRPNumber(hex: "ffffffffffffffffffffffff")!, one = SRPNumber(1)
        XCTAssertEqual(Data((a + one).bytes).hexString, "01000000000000000000000000")
        XCTAssertEqual((a + one) - one, a)
        XCTAssertEqual(Data((a * a).bytes).hexString, "fffffffffffffffffffffffe000000000000000000000001")
        XCTAssertEqual(SRPNumber(bytes: [0, 0, 5]).bytes, [5])
        XCTAssertEqual(SRPNumber(limbs: []).bytes, [0])
        XCTAssertEqual(SRPNumber(5).padded(4), [0, 0, 0, 5])
        let n = SRPClient.group
        XCTAssertEqual(SRPClient.modulus.subtract(one, SRPNumber(2)), n - one)
        XCTAssertEqual(SRPClient.modulus.multiply(n - one, n - one), one)
    }

    // MARK: - the handshake, against Apple's own extension's numbers

    private func client(for vector: Vectors.SRP) -> SRPClient {
        var draws = [bytes(vector.I), bytes(vector.a)]
        return SRPClient(base64: vector.base64) { _ in draws.removeFirst() }
    }

    func testHandshakeMatchesApplesExtension() throws {
        XCTAssertEqual(vectors.srp.count, 3)
        for vector in vectors.srp {
            let client = client(for: vector)
            XCTAssertEqual(client.tid, vector.TID)
            XCTAssertEqual(client.serialize(client.publicKey.bytes), vector.m0A)
            let proof = try client.prove(serverKey: bytes(vector.B), salt: bytes(vector.salt), code: vector.pin)
            XCTAssertEqual(Data(proof.m).hexString, vector.M)
            XCTAssertEqual(Data(proof.expected).hexString, vector.HAMK)
            XCTAssertEqual(proof.key.withUnsafeBytes { Data($0).hexString }, vector.channel)
            // A wrong code proves something else.
            let wrong = try client.prove(serverKey: bytes(vector.B), salt: bytes(vector.salt), code: "111111")
            XCTAssertNotEqual(wrong.m, proof.m)
        }
    }

    func testSaltWithLeadingZeroKeepsItsZero() throws {
        let vector = vectors.srp[2]
        XCTAssertTrue(vector.salt.hasPrefix("00"))
        let proof = try client(for: vector).prove(serverKey: bytes(vector.B), salt: bytes(vector.salt), code: vector.pin)
        XCTAssertEqual(Data(proof.m).hexString, vector.M)
    }

    func testChannelMatchesApplesFraming() throws {
        for vector in vectors.srp {
            let client = client(for: vector)
            let key = SymmetricKey(data: bytes(vector.channel))
            // Ours: ciphertext and tag, then the IV.
            let sealed = try SecretChannel.seal(Data(vector.requestPlain.utf8), key: key, iv: bytes(vector.requestIV))
            XCTAssertEqual(client.serialize(sealed, prefix: false), vector.requestSDATA)
            XCTAssertEqual(Array(sealed.suffix(16)), bytes(vector.requestIV))
            // The helper's: the IV first.
            let reply = try SecretChannel.open(client.deserialize(vector.replySDATA)!, key: key)
            XCTAssertEqual(String(decoding: reply, as: UTF8.self), vector.replyPlain)
            // Tampered with, it doesn't open.
            var bad = client.deserialize(vector.replySDATA)!
            bad[bad.count - 1] ^= 1
            XCTAssertThrowsError(try SecretChannel.open(bad, key: key))
        }
    }

    func testRefusesNumbersNoHelperSends() {
        let client = SRPClient(base64: false)
        let n = SRPClient.group
        for b in [SRPNumber(limbs: []), n, n + SRPNumber(1)] {
            XCTAssertThrowsError(try client.prove(serverKey: b.bytes, salt: [1, 2, 3], code: "123456")) {
                guard case ApplePasswordsError.badHello = $0 else { return XCTFail("\($0)") }
            }
        }
        XCTAssertThrowsError(try client.prove(serverKey: [2], salt: [], code: "123456"))
    }

    // MARK: - the messages

    private func decode(_ text: Any?) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data((text as? String ?? "").utf8))) as? [String: Any] ?? [:]
    }

    private func pake(_ object: [String: Any]) -> String {
        Data(try! JSONSerialization.data(withJSONObject: object)).base64EncodedString()
    }

    func testStartAsksForRFCProofOnly() {
        let client = SRPClient(base64: false)
        let message = AppleMessages.start(client)
        XCTAssertEqual(message["cmd"] as? Int, 2)
        let msg = decode(message["msg"])
        XCTAssertEqual(msg["QID"] as? String, "m0")
        XCTAssertEqual(msg["HSTBRSR"] as? String, "Chrome")
        let inner = (try? JSONSerialization.jsonObject(with: Data(base64Encoded: msg["PAKE"] as! String)!)) as! [String: Any]
        XCTAssertEqual(inner["TID"] as? String, client.tid)
        XCTAssertEqual(inner["MSG"] as? Int, 0)
        XCTAssertEqual(inner["PROTO"] as? [Int], [1])
        XCTAssertEqual(inner["VER"] as? String, "1.0")
    }

    func testReadStartRefusesDowngradeErrorsAndStrangers() {
        let client = SRPClient(base64: false)
        func reply(_ fields: [String: Any]) -> [String: Any] {
            var all: [String: Any] = ["TID": client.tid, "MSG": 1, "B": "0x05", "s": "0x01", "PROTO": 1]
            fields.forEach { all[$0] = $1 }
            return ["cmd": 2, "payload": ["QID": "m0", "PAKE": pake(all)]]
        }
        XCTAssertNoThrow(try AppleMessages.readStart(reply([:]), client))
        XCTAssertThrowsError(try AppleMessages.readStart(reply(["PROTO": 0]), client))
        XCTAssertThrowsError(try AppleMessages.readStart(reply(["ErrCode": 2]), client))
        XCTAssertThrowsError(try AppleMessages.readStart(reply(["TID": "0x1234"]), client))
        XCTAssertThrowsError(try AppleMessages.readStart(reply(["MSG": 3]), client))
        XCTAssertThrowsError(try AppleMessages.readStart(["cmd": 2], client))
    }

    func testReadVerify() throws {
        let vector = vectors.srp[0]
        let client = client(for: vector)
        let proof = try client.prove(serverKey: bytes(vector.B), salt: bytes(vector.salt), code: vector.pin)
        func reply(_ fields: [String: Any]) -> [String: Any] {
            var all: [String: Any] = ["TID": client.tid, "MSG": 3, "ErrCode": 0, "HAMK": vector.HAMK]
            fields.forEach { all[$0] = $1 }
            return ["cmd": 2, "payload": ["QID": "m2", "PAKE": pake(all)]]
        }
        XCTAssertNoThrow(try AppleMessages.readVerify(reply([:]), client, proof: proof))
        XCTAssertThrowsError(try AppleMessages.readVerify(reply(["ErrCode": 1]), client, proof: proof)) {
            XCTAssertEqual($0 as? ApplePasswordsError, .wrongCode)
        }
        var hamk = bytes(vector.HAMK)
        hamk[0] ^= 1
        XCTAssertThrowsError(try AppleMessages.readVerify(reply(["HAMK": Data(hamk).hexString]), client, proof: proof)) {
            XCTAssertEqual($0 as? ApplePasswordsError, .notTheHelper)
        }
        XCTAssertThrowsError(try AppleMessages.readVerify(reply(["HAMK": NSNull()]), client, proof: proof))
    }

    /// Idea 1206: each Apple Passwords row under a sign-in box names its
    /// entry, by its title or else its site, not just "Apple Passwords".
    func testRowDetailNamesTheEntry() throws {
        let read = try AppleMessages.readLoginNames(["STATUS": 0, "Entries": [
            ["USR": "ada", "sites": ["mail.example.test"], "title": "Work mail"],
            ["USR": "bob", "sites": ["https://shop.example.test/login", "example.test"]],
            ["USR": "cy", "sites": [], "title": "  "],
        ]])
        XCTAssertEqual(read.map(\.detail), [
            "Work mail · Apple Passwords",
            "shop.example.test · Apple Passwords",
            "Apple Passwords",
        ])
        XCTAssertEqual(AppleLogin(user: "dan", sites: ["", "example.test"]).detail, "example.test · Apple Passwords")
    }

    /// #2071: an entry the helper sends with no `sites` (they list only
    /// where an account was used) is kept for its `highLevelDomain`, as far
    /// as a sign-in box reaches already and no further.
    func testEntryWithNoSitesFallsBackToItsDomain() throws {
        let read = try AppleMessages.readLoginNames(["STATUS": 0, "Entries": [
            ["USR": "ada", "sites": [], "highLevelDomain": "example.test"],
            ["USR": "bob", "highLevelDomain": "example.test"],
            ["USR": "cy", "sites": ["mail.example.test"], "highLevelDomain": "other.test"],
            ["USR": "dan", "sites": [""], "highLevelDomain": "other.test"],
            ["USR": "eve", "sites": []],
        ]])
        XCTAssertEqual(read.map(\.sites), [["example.test"], ["example.test"], ["mail.example.test"], ["other.test"], []])
        let host = "accounts.example.test"
        let registrable: (String) -> String = { $0.split(separator: ".").suffix(2).joined(separator: ".") }
        // A box that is plainly a sign-in's: the site's accounts.
        XCTAssertEqual(ApplePasswords.exactFirst(read, to: host, registrable: registrable).map(\.user), ["ada", "bob", "cy"])
        // A box that only might be one: the host's own, so none of these.
        XCTAssertEqual(ApplePasswords.exactFirst(read, to: host, wide: false, registrable: registrable).map(\.user), [])
        XCTAssertEqual(ApplePasswords.exactFirst(read, to: "example.test", wide: false, registrable: registrable).map(\.user), ["ada", "bob"])
        // Its password, picked, still has to belong to the page.
        let found = try AppleMessages.readPassword(["STATUS": 0, "Entries": [
            ["USR": "ada", "PWD": "made-up-secret", "sites": [], "highLevelDomain": "example.test"],
        ]], user: "ada")
        XCTAssertEqual(found?.sites, ["example.test"])
        XCTAssertTrue(ApplePasswords.belongs(found?.sites ?? [], to: host, registrable: registrable))
        XCTAssertFalse(ApplePasswords.belongs(found?.sites ?? [], to: "evil.test", registrable: registrable))
    }

    /// #2071, Security review: a domain from `highLevelDomain` reaches no
    /// further than a listed site would. A public suffix (shared hosting, a
    /// country's second level) matches its own name only, never a
    /// stranger's subdomain under it; an address only itself; and without
    /// the suffix list, the host alone.
    func testDomainFallbackStopsAtPublicSuffixes() throws {
        let suffixes: Set = ["test", "io", "github.io", "uk", "co.uk", "com", "blogspot.com"]
        let registrable: (String) -> String = { Registrable.domain(of: $0, isSuffix: { suffixes.contains($0) }) }
        func offered(_ domain: String, to host: String, list: Bool = true) throws -> Bool {
            let read = try AppleMessages.readLoginNames(["STATUS": 0, "Entries": [["USR": "ada", "sites": [], "highLevelDomain": domain]]])
            let plain: (String) -> String = { Registrable.domain(of: $0, isSuffix: nil) }
            return !ApplePasswords.exactFirst(read, to: host, registrable: list ? registrable : plain).isEmpty
        }
        XCTAssertTrue(try offered("alice.github.io", to: "alice.github.io"))
        XCTAssertFalse(try offered("alice.github.io", to: "mallory.github.io"))
        XCTAssertFalse(try offered("github.io", to: "mallory.github.io"))
        XCTAssertFalse(try offered("co.uk", to: "mallory.co.uk"))
        XCTAssertFalse(try offered("blogspot.com", to: "mallory.blogspot.com"))
        XCTAssertTrue(try offered("bbc.co.uk", to: "account.bbc.co.uk"))
        XCTAssertFalse(try offered("bbc.co.uk", to: "bbc.co.uk.evil.test"))
        XCTAssertFalse(try offered("example.test", to: "example.test.evil.test"))
        XCTAssertFalse(try offered("example.test", to: "notexample.test"))
        XCTAssertTrue(try offered("10.0.0.1", to: "10.0.0.1"))
        XCTAssertFalse(try offered("0.0.1", to: "10.0.0.1"))
        XCTAssertFalse(try offered("example.test", to: "accounts.example.test", list: false))
        XCTAssertTrue(ApplePasswords.belongs(["example.test"], to: "www.example.test", registrable: registrable))
    }

    func testReadingAnswers() throws {
        let names = try AppleMessages.readLoginNames(["STATUS": 0, "Entries": [
            ["USR": "ada@example.test", "sites": ["example.test"]],
            ["USR": "Passwords not saved", "sites": ["example.test"]],
        ]])
        XCTAssertEqual(names.map(\.user), ["ada@example.test"])
        let numbered = try AppleMessages.readLoginNames(["STATUS": 0, "Entry_1": ["USR": "b", "sites": []],
                                                         "Entry_0": ["USR": "a", "sites": []]])
        XCTAssertEqual(numbered.map(\.user), ["a", "b"])
        // Counted as numbers: Entry_10 comes after Entry_9, not after Entry_1.
        var eleven: [String: Any] = ["STATUS": 0]
        for n in 0...10 { eleven["Entry_\(n)"] = ["USR": "u\(n)", "sites": []] }
        XCTAssertEqual(try AppleMessages.readLoginNames(eleven).map(\.user), (0...10).map { "u\($0)" })
        XCTAssertEqual(try AppleMessages.readLoginNames(["STATUS": 3]), [])
        XCTAssertThrowsError(try AppleMessages.readLoginNames(["STATUS": 9])) {
            XCTAssertEqual($0 as? ApplePasswordsError, .status(9))
        }
        let found = try AppleMessages.readPassword(["STATUS": 0, "Entries": [
            ["USR": "other", "PWD": "x", "sites": ["example.test"]],
            ["USR": "ada", "PWD": "made-up-secret", "sites": ["example.test"]],
        ]], user: "ada")
        XCTAssertEqual(found?.password, "made-up-secret")
        XCTAssertNil(try AppleMessages.readPassword(["STATUS": 0, "Entries": [["USR": "ada", "PWD": "Not Included"]]], user: "ada"))
        XCTAssertNil(try AppleMessages.readPassword(["STATUS": 0, "Entries": [["USR": "eve", "PWD": "x"]]], user: "ada"))
    }

    func testAskingForCodesReadsTheFieldsTheHelperReads() throws {
        let client = SRPClient(base64: false)
        let key = SymmetricKey(size: .bits128)
        func question(_ message: [String: Any]) throws -> [String: Any] {
            let smsg = decode(decode(message["payload"])["SMSG"])
            let sealed = try XCTUnwrap(client.deserialize(smsg["SDATA"] as? String ?? ""))
            let iv = Array(sealed.suffix(16)), body = sealed.dropLast(16)
            let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: iv), ciphertext: body.dropLast(16), tag: body.suffix(16))
            return decode(String(decoding: try AES.GCM.open(box, using: key), as: UTF8.self))
        }
        let list = try AppleMessages.codes(host: "sso.example.test", tab: 3, client: client, key: key)
        XCTAssertEqual(list["cmd"] as? Int, 16)
        let asked = try question(list)
        XCTAssertEqual(asked["ACT"] as? Int, 5, "a listing, not the codes")
        XCTAssertEqual(asked["TYPE"] as? String, "oneTimeCodes")
        XCTAssertEqual(asked["frameURLs"] as? [String], ["https://sso.example.test/"])
        let one = try AppleMessages.code(host: "sso.example.test", tab: 3, client: client, key: key)
        XCTAssertEqual(one["cmd"] as? Int, 17, "the command that puts up the Mac's prompt")
        XCTAssertEqual(try question(one)["ACT"] as? Int, 2)
    }

    func testReadingCodes() throws {
        let ada = AppleCode(user: "ada", domain: "example.test")
        let codes = try AppleMessages.readCodes(["STATUS": 0, "Entries": [
            ["username": "ada", "domain": "example.test", "source": "totp"],
            // One that came by message is the Mac's to deliver, not these.
            ["username": "", "domain": "example.test", "source": "messages", "guid": "made-up-guid"],
            ["username": "bob", "domain": "example.test", "source": "sms"],
            ["username": "no-site"],
        ]])
        XCTAssertEqual(codes, [ada])
        // A listing's answer keeps no code, even handed one.
        let handed = try AppleMessages.readCodes(["STATUS": 0, "Entry_0": ["username": "ada", "domain": "example.test", "code": "123456"]])
        XCTAssertEqual(handed, [ada])
        XCTAssertFalse(String(describing: handed).contains("123456"))
        XCTAssertEqual(try AppleMessages.readCodes(["STATUS": 3]), [])
        XCTAssertThrowsError(try AppleMessages.readCodes(["STATUS": 9])) {
            XCTAssertEqual($0 as? ApplePasswordsError, .status(9))
        }

        func code(_ value: Any, user: String = "ada") throws -> String? {
            try AppleMessages.readCode(["STATUS": 0, "Entries": [
                ["username": "other", "domain": "example.test", "source": "totp", "code": "999999"],
                ["username": user, "domain": "example.test", "source": "totp", "code": value],
            ]], for: ada)
        }
        XCTAssertEqual(try code("058578"), "058578")
        XCTAssertEqual(try code("058 578"), "058578", "as the Passwords app shows it")
        XCTAssertEqual(try code("7GX2K"), "7GX2K", "not every code is digits")
        XCTAssertNil(try code("123456", user: "eve"), "another account's is not this one's")
        // Nothing that could do something once in a page.
        for bad in ["", "123", "1234567890123", "12`34;56", "<b>12</b>", "١٢٣٤٥٦"] {
            XCTAssertNil(try code(bad), bad)
        }
        XCTAssertNil(try code(123456))
        XCTAssertNil(try AppleMessages.readCode(["STATUS": 3], for: ada))
        XCTAssertThrowsError(try AppleMessages.readCode(["STATUS": 1], for: ada))
    }

    // MARK: - which pages, which accounts

    func testOffersOnlyHttpsInOrdinaryTabs() {
        XCTAssertEqual(ApplePasswords.offers(on: URL(string: "https://Accounts.Example.com/login"), privateTab: false), "accounts.example.com")
        XCTAssertNil(ApplePasswords.offers(on: URL(string: "https://example.com/"), privateTab: true))
        XCTAssertNil(ApplePasswords.offers(on: URL(string: "http://example.com/"), privateTab: false))
        XCTAssertNil(ApplePasswords.offers(on: URL(string: "file:///tmp/login.html"), privateTab: false))
        XCTAssertNil(ApplePasswords.offers(on: URL(string: "chrome-extension://abc/popup.html"), privateTab: false))
        XCTAssertNil(ApplePasswords.offers(on: nil, privateTab: false))
    }

    func testCodesGoToTheirHostAndTheHostsUnderIt() {
        let suffixes: Set<String> = ["com", "edu", "co.uk", "uk", "github.io", "io", "test"]
        func code(_ domain: String, _ host: String, wide: Bool = true) -> Bool {
            ApplePasswords.codeBelongs(domain, to: host, wide: wide, isSuffix: { suffixes.contains($0) })
        }
        // Idea 1346: the entry is udg.edu's, the SSO is on adas.udg.edu.
        XCTAssertTrue(code("udg.edu", "adas.udg.edu"))
        XCTAssertFalse(code("udg.edu", "adas.udg.edu", wide: false), "a guess: this host's codes alone")
        XCTAssertTrue(code("udg.edu", "udg.edu", wide: false))
        XCTAssertTrue(code("www.example.com", "example.com", wide: false))
        XCTAssertTrue(code("https://example.com/login", "sso.example.com"))
        // Never a sibling, nor above the page, nor across a public suffix.
        XCTAssertFalse(code("company.okta.com", "evil.okta.com"))
        XCTAssertFalse(code("accounts.example.com", "example.com"))
        XCTAssertFalse(code("alice.github.io", "mallory.github.io"))
        XCTAssertFalse(code("github.io", "mallory.github.io"))
        XCTAssertFalse(code("co.uk", "bbc.co.uk"))
        XCTAssertFalse(code("example.com", "evil-example.com"))
        XCTAssertFalse(code("example.com", "example.com.evil.test"))
        XCTAssertFalse(code("0.1", "10.0.0.1"))
        XCTAssertFalse(code("", "example.com"))
        // No suffix list to check against: the host alone.
        XCTAssertFalse(ApplePasswords.codeBelongs("udg.edu", to: "adas.udg.edu", isSuffix: nil))
    }

    func testAccountsMatchTheSiteAsSearchsOwnDo() {
        let registrable: (String) -> String = { host in
            let parts = host.split(separator: ".")
            if host.hasSuffix(".co.uk") { return parts.suffix(3).joined(separator: ".") }
            return parts.suffix(2).joined(separator: ".")
        }
        func belongs(_ sites: [String], _ host: String) -> Bool { ApplePasswords.belongs(sites, to: host, registrable: registrable) }
        XCTAssertTrue(belongs(["example.com"], "accounts.example.com"))
        XCTAssertTrue(belongs(["www.example.com"], "example.com"))
        XCTAssertTrue(belongs(["https://login.example.com/"], "example.com"))
        XCTAssertTrue(belongs(["other.test", "example.com"], "example.com"))
        XCTAssertFalse(belongs(["example.net"], "example.com"))
        XCTAssertFalse(belongs(["evil-example.com"], "example.com"))
        XCTAssertFalse(belongs(["example.com.evil.test"], "example.com"))
        XCTAssertFalse(belongs(["bbc.co.uk"], "other.co.uk"))
        XCTAssertFalse(belongs([], "example.com"))
    }

    func testTheHostsOwnAccountsComeBeforeTheSites() {
        let registrable: (String) -> String = { $0.split(separator: ".").suffix(2).joined(separator: ".") }
        let qa = AppleLogin(user: "qa", sites: ["admin-qa.example.com"])
        let prod = AppleLogin(user: "prod", sites: ["admin.example.com"])
        let root = AppleLogin(user: "root", sites: ["example.com"])
        func ordered(_ host: String, wide: Bool = true) -> [AppleLogin] {
            ApplePasswords.exactFirst([qa, root, prod], to: host, wide: wide, registrable: registrable)
        }
        XCTAssertEqual(ordered("admin.example.com"), [prod, qa, root])
        XCTAssertEqual(ordered("admin-qa.example.com"), [qa, root, prod])
        XCTAssertEqual(ordered("accounts.example.com"), [qa, root, prod], "none of its own: the site's, as they came")
        XCTAssertEqual(ordered("admin.example.com", wide: false), [prod])
    }

    func testEveryAccountForTheSiteIsOffered() {
        // #1525: the list under the box stopped at five, so a sixth account
        // kept in the Passwords app could never be picked.
        let registrable: (String) -> String = { $0.split(separator: ".").suffix(2).joined(separator: ".") }
        let many = (1...8).map { AppleLogin(user: "user\($0)@example.com", sites: ["example.com"]) }
        let elsewhere = AppleLogin(user: "other@example.net", sites: ["example.net"])
        let mine = [Kept(host: "example.com", user: "USER3@example.com")]
        let offered = ApplePasswords.offered(many + [elsewhere], to: "accounts.example.com", besides: mine,
                                             registrable: registrable)
        XCTAssertEqual(offered, many.filter { $0.user != "user3@example.com" },
                       "all of the site's, less the one Search's own list already has")
    }

    func testFillIsRecognisedWithoutKeepingThePassword() {
        let fill = AppleFill(host: "accounts.example.test", user: "ada", password: "made-up-secret")
        XCTAssertTrue(fill.matches(host: "accounts.example.test", user: "ada", password: "made-up-secret"))
        XCTAssertFalse(fill.matches(host: "accounts.example.test", user: "ada", password: "changed"))
        XCTAssertFalse(fill.matches(host: "accounts.example.test", user: "bob", password: "made-up-secret"))
        XCTAssertFalse(fill.matches(host: "elsewhere.test", user: "ada", password: "made-up-secret"))
        XCTAssertFalse(String(describing: fill).contains("made-up-secret"))
    }

    // MARK: - the helper on this Mac

    func testOnlyApplesSignedHelperIsRun() throws {
        // A bundle claiming the name, not signed by Apple, is never picked.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("apw-fake-\(UUID().uuidString)")
        let bundle = folder.appendingPathComponent("PasswordManagerBrowserExtensionHelper.app")
        try FileManager.default.createDirectory(at: bundle.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let program = bundle.appendingPathComponent("Contents/MacOS/PasswordManagerBrowserExtensionHelper")
        try "#!/bin/sh\n".write(to: program, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        XCTAssertFalse(AppleHelper.isApples(bundle))
        // Apple's, where this Mac has it: only its signature is read, it is not run.
        let real = URL(fileURLWithPath: "/System/Cryptexes/App/System/Library/CoreServices/PasswordManagerBrowserExtensionHelper.app")
        if FileManager.default.fileExists(atPath: real.path) {
            XCTAssertTrue(AppleHelper.isApples(real))
            XCTAssertEqual(AppleHelper.program()?.lastPathComponent, "PasswordManagerBrowserExtensionHelper")
        }
        // Something Apple signed that isn't the helper doesn't pass either.
        XCTAssertFalse(AppleHelper.isApples(URL(fileURLWithPath: "/System/Applications/Calculator.app")))
    }

    // MARK: - the whole flow, against a made-up helper in memory

    func testPairAskAndFill() async throws {
        let fake = FakeHelper(code: "246810")
        let apple = ApplePasswords(makeLink: { fake })
        await apple.connect()
        XCTAssertEqual(apple.state, .code)
        XCTAssertEqual(fake.handshakes, 1)
        // Names can't be asked for before pairing.
        let early = await apple.logins(for: "example.test", tab: UUID())
        XCTAssertEqual(early, [])

        await apple.enter("246810")
        XCTAssertEqual(apple.state, .paired)
        let tab = UUID()
        let names = await apple.logins(for: "accounts.example.test", tab: tab)
        XCTAssertEqual(names.map(\.user), ["ada@example.test"])
        XCTAssertEqual(fake.asked.last?["URL"] as? String, "accounts.example.test")
        XCTAssertEqual(fake.asked.last?["ACT"] as? Int, 5)
        XCTAssertNil(fake.asked.last?["PWD"])
        let found = await apple.password(for: "ada@example.test", host: "accounts.example.test", tab: tab)
        XCTAssertEqual(found?.password, "made-up-secret")
        XCTAssertEqual(fake.asked.last?["ACT"] as? Int, 2)
        let none = await apple.password(for: "nobody", host: "accounts.example.test", tab: tab)
        XCTAssertNil(none)

        // Off: the helper is told goodbye and stopped.
        apple.disconnect()
        XCTAssertEqual(apple.state, .idle)
        XCTAssertTrue(fake.ended)
        XCTAssertTrue(fake.stopped)
        let after = await apple.logins(for: "accounts.example.test", tab: tab)
        XCTAssertEqual(after, [])
    }

    func testCodesListedFirstAndAskedForOnlyWhenPicked() async throws {
        let fake = FakeHelper(code: "246810")
        let apple = ApplePasswords(makeLink: { fake })
        let early = await apple.codes(for: "example.test", tab: UUID())
        XCTAssertEqual(early, [])
        await apple.connect()
        await apple.enter("246810")
        let tab = UUID()
        let listed = await apple.codes(for: "sso.example.test", tab: tab)
        XCTAssertEqual(listed, [AppleCode(user: "ada@example.test", domain: "example.test")])
        XCTAssertEqual(fake.commands, [16], "the list only: no prompt, no code")
        let wanted = try XCTUnwrap(listed.first)
        let code = await apple.code(of: wanted, host: "sso.example.test", tab: tab)
        XCTAssertEqual(code, "135790")
        XCTAssertEqual(fake.commands, [16, 17])
        XCTAssertEqual(fake.asked.last?["ACT"] as? Int, 2)
        let nobody = await apple.code(of: AppleCode(user: "nobody", domain: "example.test"), host: "sso.example.test", tab: tab)
        XCTAssertNil(nobody)
        apple.disconnect()
        let after = await apple.code(of: wanted, host: "sso.example.test", tab: tab)
        XCTAssertNil(after)
    }

    /// Apple's extension's Open Passwords App: the helper is asked, unsealed,
    /// to look up the page's host, and nothing of the page past its host
    /// goes. Not before pairing, as the extension never offers it then.
    func testOpenPasswordsAppAsksTheHelperForTheHostAlone() async {
        let fake = FakeHelper(code: "246810")
        let apple = ApplePasswords(makeLink: { fake })
        XCTAssertFalse(apple.openApp(searching: "auth.example.test"), "nothing to tell before pairing")
        await apple.connect()
        XCTAssertFalse(apple.openApp(searching: "auth.example.test"))
        XCTAssertEqual(fake.opened.count, 0)
        await apple.enter("246810")
        XCTAssertTrue(apple.openApp(searching: "auth.example.test"))
        XCTAssertEqual(fake.opened.count, 1)
        let sent = try? XCTUnwrap(fake.opened.first)
        XCTAssertEqual(sent?["cmd"] as? Int, 13)
        XCTAssertEqual(sent?["searchQueryURL"] as? String, "https://auth.example.test/")
        XCTAssertEqual(Set(sent?.keys.map { $0 } ?? []), ["cmd", "searchQueryURL"], "no tab, no path, nothing sealed")
        XCTAssertEqual(apple.state, .paired, "no answer is waited for")
        apple.disconnect()
        XCTAssertFalse(apple.openApp(searching: "auth.example.test"))
    }

    func testChangesRecheckTheExactAccountAndRequireAnAcknowledgement() async throws {
        let fake = FakeHelper(code: "246810")
        let apple = await paired(fake)
        let user = "ada@example.test", origin = "https://example.test"
        let account = AppleLogin(user: user, sites: ["example.test"])
        let grouped = try AppleMessages.readSaveLogins([
            "STATUS": 0, "Entries": [["USR": user, "highLevelDomain": "example.test"]]
        ], explicitSites: true)
        XCTAssertFalse(ApplePasswords.canUpdate(grouped, user: user, origin: origin))
        XCTAssertFalse(ApplePasswords.canUpdate([account, account], user: user, origin: origin))
        XCTAssertFalse(ApplePasswords.canUpdate([account], user: user, origin: origin + ":8443"))
        XCTAssertFalse(ApplePasswords.canUpdate([account], user: user, origin: "https://www.example.test"))
        func update(_ name: String) async throws -> ApplePasswords.SaveResult {
            try await apple.saveLogin(user: name, password: "synthetic-new", origin: origin, tab: UUID(), updating: true)
        }
        let missing = try await update("gone@example.test")
        XCTAssertEqual(missing, .accountChanged)
        XCTAssertEqual(fake.commands, [4])
        fake.saveReply = .accounts
        let unclear = try await update(user)
        XCTAssertEqual(unclear, .unconfirmed)
        fake.saveReply = .sealed(0)
        let result = try await update(user)
        XCTAssertEqual(result, .saved)
        XCTAssertEqual(fake.commands, [4, 4, 6, 4, 6])
        let sent = try XCTUnwrap(fake.saveMessage)
        XCTAssertEqual(decode(sent["payload"])["QID"] as? String, "CmdChangePasswordForLoginName_URL")
        XCTAssertNil(sent["url"])
        XCTAssertEqual(fake.asked.last?["PWD"] as? String, "")
        XCTAssertEqual(fake.asked.last?["NPWD"] as? String, "synthetic-new")
    }

    func testSaveNewLoginPreflightsAndUsesTheOfficialSealedRequest() async throws {
        let fake = FakeHelper(code: "246810")
        fake.saveReply = .accounts
        let apple = await paired(fake)
        let origin = "https://login.example.test:8443", user = "new@example.test"
        let result = try await apple.saveLogin(user: user, password: "synthetic-secret", origin: origin, tab: UUID())
        XCTAssertEqual(result, .saved)
        XCTAssertEqual(fake.commands, [4, 6])
        XCTAssertEqual(fake.asked.first?["URL"] as? String, "login.example.test")
        XCTAssertEqual(fake.asked.last as? NSDictionary, [
            "ACT": 4, "URL": "", "USR": "", "PWD": "", "NURL": origin, "NUSR": user, "NPWD": "synthetic-secret"
        ] as NSDictionary)
        let sent = try XCTUnwrap(fake.saveMessage)
        XCTAssertNil(sent["url"])
        XCTAssertEqual(sent["frameId"] as? Int, 0)
        let payload = decode(sent["payload"])
        XCTAssertEqual(payload["QID"] as? String, "CmdNewAccount4URL")
        XCTAssertFalse((sent["payload"] as? String ?? "").contains("synthetic-secret"))
        XCTAssertFalse((sent["payload"] as? String ?? "").contains(user))
    }

    func testSaveSkipsAnExistingAccountAndRejectsAnUnclearLookup() async throws {
        let fake = FakeHelper(code: "246810")
        let apple = await paired(fake)
        let origin = "https://example.test"
        let existing = try await apple.saveLogin(user: "ada@example.test", password: "different",
                                                    origin: origin, tab: UUID())
        XCTAssertEqual(existing, .alreadyExists)
        fake.status = 0 // Success marker with no valid account list.
        do {
            _ = try await apple.saveLogin(user: "new", password: "synthetic", origin: origin, tab: UUID())
            XCTFail("A malformed lookup must stop the save")
        } catch ApplePasswordsError.malformed {}
        XCTAssertEqual(fake.commands, [4, 4])
        XCTAssertThrowsError(try AppleMessages.readSaveLogins(["STATUS": false]))
        let never: [String: Any] = ["STATUS": 0, "Entries": [["USR": "Passwords\u{a0}not\u{a0}saved"]]]
        XCTAssertThrowsError(try AppleMessages.readSaveLogins(never))
    }

    /// A password kept with no user name for the site: it takes nobody's name
    /// and is never the one updated, and it no longer stops every save on that
    /// site (#2898). A name that isn't text still does, and what the answer
    /// looked like is said without any of its values.
    func testAnAccountKeptWithNoNameDoesNotStopASave() throws {
        let named: [String: Any] = ["USR": "ada@example.test", "sites": ["example.test"]]
        for nameless in [["sites": ["example.test"]], ["USR": NSNull(), "sites": ["example.test"]]] as [[String: Any]] {
            for answer in [["STATUS": 0, "Entries": [nameless, named]],
                           ["STATUS": 0, "Entry_0": nameless, "Entry_1": named]] as [[String: Any]] {
                for explicit in [true, false] {
                    let read = try AppleMessages.readSaveLogins(answer, explicitSites: explicit)
                    XCTAssertEqual(read.map(\.user), ["ada@example.test"])
                    XCTAssertEqual(ApplePasswords.updateAccounts(read, origin: "https://example.test"), ["ada@example.test"])
                }
            }
            XCTAssertEqual(try AppleMessages.readSaveLogins(["STATUS": 0, "Entries": [nameless]]), [])
        }
        let secret = "secret.example.test"
        for answer in [["STATUS": 0], ["STATUS": 0, "Entries": secret], ["STATUS": 0, "Entries": [named, [:]]],
                       ["STATUS": 0, "Entries": [["user": secret, "PWD": secret]]], ["STATUS": 0, "Entry_0": ["user": secret, "sites": []]],
                       ["STATUS": 0, "Entries": [["USR": [secret], "sites": [secret]]]], ["STATUS": 0, "Entries": [["USR": 7, "sites": [secret]]]]] as [[String: Any]] {
            XCTAssertThrowsError(try AppleMessages.readSaveLogins(answer)) { error in
                guard case ApplePasswordsError.malformed(let why) = error else { return XCTFail("\(error)") }
                XCTAssertTrue(why.contains("STATUS"), why)
                XCTAssertFalse(why.contains(secret), why)
            }
        }
    }

    func testSaveRequiresConfirmationAndHandlesRefusalOrSessionLoss() async throws {
        let fake = FakeHelper(code: "246810")
        let apple = await paired(fake)
        func save() async throws -> ApplePasswords.SaveResult {
            try await apple.saveLogin(user: "new", password: "synthetic",
                                         origin: "https://example.test", tab: UUID())
        }
        fake.saveReply = .sealed(0)
        let saved = try await save()
        XCTAssertEqual(saved, .saved)
        fake.saveReply = .bare
        let unconfirmed = try await save()
        XCTAssertEqual(unconfirmed, .unconfirmed)
        fake.saveReply = .malformed
        do {
            _ = try await save()
            XCTFail("A malformed reply cannot confirm a save")
        } catch ApplePasswordsError.malformed {}
        fake.saveReply = .sealed(5)
        do {
            _ = try await save()
            XCTFail("The helper refused the write")
        } catch ApplePasswordsError.status(5) {}
        fake.saveReply = .sealed(7)
        let duplicate = try await save()
        XCTAssertEqual(duplicate, .alreadyExists)
        fake.saveReply = .sealed(9)
        do {
            _ = try await save()
            XCTFail("The helper lost its session")
        } catch ApplePasswordsError.status(9) {}
        XCTAssertEqual(apple.state, .idle)
        XCTAssertTrue(fake.stopped)
    }

    /// Apple's helper ends a save with status 0 and no list, saved or turned
    /// down: read as a list, that was an error after every one of them
    /// (#2898). The names are asked for again, and say which it was.
    func testASaveAnsweredWithNoListIsLookedUpAgain() async throws {
        let fake = FakeHelper(code: "246810")
        let apple = await paired(fake)
        func save(_ user: String, updating: Bool = false) async throws -> ApplePasswords.SaveResult {
            try await apple.saveLogin(user: user, password: "synthetic", origin: "https://login.example.test",
                                      tab: UUID(), updating: updating)
        }
        fake.saveReply = .silent(kept: true)
        let kept = try await save("new")
        XCTAssertEqual(kept, .saved, "filed under the site's domain, as Apple does")
        XCTAssertEqual(fake.commands, [4, 6, 4])

        fake.saveReply = .silent(kept: false)
        let refused = try await save("other")
        XCTAssertEqual(refused, .unconfirmed, "Not Now in the helper's own question")
        XCTAssertEqual(apple.state, .paired)

        // The look afterwards unreadable: sent all the same, so not "couldn't save".
        fake.namesAfterSave = ["STATUS": 0]
        fake.saveReply = .silent(kept: true)
        // The lookup before the write reads the same answer here, and stops.
        do {
            _ = try await save("third")
            XCTFail("An unreadable lookup must stop the save")
        } catch {
            XCTAssertEqual(apple.saveStep, .lookup)
            XCTAssertEqual(apple.saveWords(for: error),
                           "Apple's Passwords helper answered in a way Search doesn't know (looking up the site's accounts)")
        }
        let second = FakeHelper(code: "246810")
        second.saveReply = .silent(kept: true)
        second.namesAfterSave = ["STATUS": 0]
        let other = await paired(second)
        let unread = try await other.saveLogin(user: "new", password: "synthetic", origin: "https://example.test", tab: UUID())
        XCTAssertEqual(unread, .unconfirmed)
        XCTAssertEqual(second.commands, [4, 6, 4])
        XCTAssertEqual(other.state, .paired)
    }

    /// A change answered the same way proves nothing: the name was there before.
    func testAChangeAnsweredWithNoListStaysUnconfirmed() async throws {
        let fake = FakeHelper(code: "246810")
        fake.saveReply = .silent(kept: false)
        let apple = await paired(fake)
        let result = try await apple.saveLogin(user: "ada@example.test", password: "synthetic",
                                               origin: "https://example.test", tab: UUID(), updating: true)
        XCTAssertEqual(result, .sent, "taken by the helper, which doesn't say more: never said to be updated")
        XCTAssertEqual(fake.commands, [4, 6], "no password read back to find out")
    }

    /// Whatever goes wrong with the look after a save, it is neither "saved"
    /// nor "couldn't save", nor an offer to replace the account just made.
    func testALookAfterASaveThatFailsIsNeverSaved() async throws {
        func save(_ change: (FakeHelper) -> Void) async throws -> (ApplePasswords.SaveResult, ApplePasswords) {
            let fake = FakeHelper(code: "246810")
            fake.saveReply = .silent(kept: true)
            change(fake)
            let apple = await paired(fake)
            let result = try await apple.saveLogin(user: "new", password: "synthetic", origin: "https://example.test", tab: UUID())
            XCTAssertEqual(fake.commands, [4, 6, 4])
            return (result, apple)
        }
        for (answer, state) in [(["STATUS": 7], .paired), (["STATUS": 3], .paired), (["STATUS": 9], .idle),
                                (["STATUS": 0, "Entries": [["USR": "new", "sites": ["elsewhere.test"]]]], .paired),
                                (["STATUS": 0, "Entries": [["USR": "Passwords not saved", "sites": ["example.test"]]]], .paired)]
            as [([String: Any], ApplePasswords.State)] {
            let (result, apple) = try await save { $0.namesAfterSave = answer }
            XCTAssertEqual(result, .unconfirmed, "\(answer)")
            XCTAssertEqual(apple.state, state, "\(answer)")
        }
        let (gone, apple) = try await save { $0.goneAfterSave = true }
        XCTAssertEqual(gone, .unconfirmed)
        XCTAssertEqual(apple.state, .idle)
    }

    /// Two saves and a page's own question at once: each waits for the
    /// other's look afterwards, and gets its own answer.
    func testSavesAtOnceKeepTheirOwnAnswers() async throws {
        let fake = FakeHelper(code: "246810")
        fake.saveReply = .silent(kept: true)
        let apple = await paired(fake)
        let tab = UUID()
        async let first = apple.saveLogin(user: "one", password: "synthetic", origin: "https://example.test", tab: tab)
        async let second = apple.saveLogin(user: "two", password: "synthetic", origin: "https://example.test", tab: UUID())
        async let changed = apple.saveLogin(user: "ada@example.test", password: "synthetic", origin: "https://example.test",
                                            tab: tab, updating: true)
        async let names = apple.logins(for: "example.test", tab: tab)
        let (a, b, c, d) = try await (first, second, changed, names)
        XCTAssertEqual([a, b, c], [.saved, .saved, .sent])
        XCTAssertTrue(d.contains { $0.user == "ada@example.test" })
        XCTAssertEqual(fake.commands.filter { $0 == 6 }.count, 3)
        XCTAssertEqual(apple.state, .paired)
    }

    /// An entry as Apple's helper writes one: null for a name, a title or a
    /// site it hasn't, the domain always there, the list and its copies.
    func testReadsTheHelpersOwnShapeOfAnEntry() throws {
        func entry(_ user: Any, _ sites: [Any]) -> [String: Any] {
            ["USR": user, "customTitle": NSNull(), "sites": sites, "PWD": "Not Included", "highLevelDomain": "example.test"]
        }
        let named = entry("ada@example.test", ["example.test"])
        for odd in [entry(NSNull(), ["example.test"]), entry(NSNull(), [NSNull()]), entry(NSNull(), [])] {
            let answer: [String: Any] = ["STATUS": 0, "Entries": [odd, named], "Entry_0": odd, "Entry_1": named,
                                         "RequiresUserAuthenticationToFill": false]
            XCTAssertEqual(try AppleMessages.readSaveLogins(answer, explicitSites: true).map(\.user), ["ada@example.test"])
            XCTAssertEqual(try AppleMessages.readSaveLogins(answer).map(\.user), ["ada@example.test"])
            XCTAssertEqual(try AppleMessages.readLoginNames(answer).map(\.user), ["ada@example.test"])
        }
        XCTAssertEqual(try AppleMessages.readSaveLogins(["STATUS": 3, "RequiresUserAuthenticationToFill": true]), [])
    }

    func testSaveDoesNotStartPairingOrWriteAfterCancellation() async throws {
        let fake = FakeHelper(code: "246810")
        let apple = ApplePasswords(makeLink: { fake })
        let origin = "https://example.test", tab = UUID()
        await apple.connect()
        apple.disconnect() // Cancel from the pairing card.
        do {
            _ = try await apple.saveLogin(user: "new", password: "synthetic", origin: origin, tab: tab)
            XCTFail("An unpaired helper cannot save")
        } catch is ApplePasswords.Unavailable {}
        XCTAssertEqual(fake.handshakes, 1)
        XCTAssertEqual(fake.commands, [])

        let paired = await paired(fake)
        var wanted = true
        do {
            _ = try await paired.saveLogin(user: "new", password: "synthetic", origin: origin, tab: tab) {
                defer { wanted = false }
                return wanted
            }
            XCTFail("Consent withdrawn during the lookup must stop the save")
        } catch is CancellationError {}
        XCTAssertEqual(fake.commands, [4])
    }

    func testSaveOriginUsesOnlyTheExactHTTPSOrigin() {
        XCTAssertEqual(ApplePasswords.saveOrigin(for: URL(string: "https://WWW.example.test:8443/new?secret=value")),
                       "https://www.example.test:8443")
        XCTAssertNil(ApplePasswords.saveOrigin(for: URL(string: "http://example.test")))
        XCTAssertNil(ApplePasswords.saveOrigin(for: URL(string: "https://example.test:65536")))
    }

    func testAHelperThatDoesntFillCodesIsNotAskedForThem() async {
        let fake = FakeHelper(code: "246810")
        fake.fillsCodes = false
        let apple = ApplePasswords(makeLink: { fake })
        await apple.connect()
        await apple.enter("246810")
        XCTAssertEqual(apple.state, .paired)
        let listed = await apple.codes(for: "sso.example.test", tab: UUID())
        let code = await apple.code(of: AppleCode(user: "ada@example.test", domain: "example.test"), host: "sso.example.test", tab: UUID())
        XCTAssertEqual(listed, [])
        XCTAssertNil(code)
        XCTAssertEqual(fake.commands, [])
    }

    func testWrongCodeNeedsANewPairing() async {
        let fake = FakeHelper(code: "246810")
        let apple = ApplePasswords(makeLink: { fake })
        await apple.connect()
        await apple.enter("135791")
        XCTAssertEqual(apple.state, .idle)
        XCTAssertNotNil(apple.trouble)
        // The old code can't be tried again: Connect starts a new handshake.
        await apple.enter("246810")
        XCTAssertEqual(apple.state, .idle)
        await apple.connect()
        XCTAssertEqual(fake.handshakes, 2)
        await apple.enter("246810")
        XCTAssertEqual(apple.state, .paired)
    }

    /// Disconnect and Connect again while a typed code is still being
    /// worked out: that old code's answer leaves the new pairing alone.
    @MainActor
    func testCodeFromAPairingGoneLeavesTheNextOneAlone() async {
        let fake = FakeHelper(code: "246810")
        let apple = ApplePasswords(makeLink: { fake })
        await apple.connect()
        let stale = Task { await apple.enter("246810") }
        while apple.state != .checking { await Task.yield() }
        // Nothing else runs on the main actor between these two: the old
        // code is still being worked out off it.
        apple.disconnect()
        await apple.connect()
        await stale.value
        XCTAssertEqual(apple.state, .code)
        XCTAssertNil(apple.trouble)
        XCTAssertEqual(fake.handshakes, 2)
        await apple.enter("246810")
        XCTAssertEqual(apple.state, .paired)
        XCTAssertEqual(fake.verifications, 1)
    }

    func testNotACodeIsNotSent() async {
        let fake = FakeHelper(code: "246810")
        let apple = ApplePasswords(makeLink: { fake })
        await apple.connect()
        await apple.enter("12345")
        await apple.enter("abcdef")
        XCTAssertEqual(apple.state, .code)
        XCTAssertEqual(fake.verifications, 0)
    }

    func testImpostorHelperIsRefused() async {
        let fake = FakeHelper(code: "246810")
        fake.lieAboutProof = true
        let apple = ApplePasswords(makeLink: { fake })
        await apple.connect()
        await apple.enter("246810")
        XCTAssertEqual(apple.state, .idle)
        XCTAssertTrue(fake.stopped)
    }

    func testSignedOutOrHelperGoneDropsThePairing() async {
        let fake = FakeHelper(code: "246810")
        let apple = ApplePasswords(makeLink: { fake })
        await apple.connect()
        await apple.enter("246810")
        XCTAssertEqual(apple.state, .paired)
        fake.onMessage?(["cmd": 10])
        XCTAssertEqual(apple.state, .idle)

        let again = FakeHelper(code: "111222")
        let other = ApplePasswords(makeLink: { again })
        await other.connect()
        await other.enter("111222")
        XCTAssertEqual(other.state, .paired)
        again.onEnd?()
        XCTAssertEqual(other.state, .idle)
        let after = await other.logins(for: "example.test", tab: UUID())
        XCTAssertEqual(after, [])
    }

    // MARK: - keeping the helper running (#1122)

    private func paired(_ fake: FakeHelper, keepAliveEvery: TimeInterval = 3600, made: (() -> Void)? = nil) async -> ApplePasswords {
        let apple = ApplePasswords(makeLink: { made?(); return fake }, keepAliveEvery: keepAliveEvery)
        await apple.connect()
        await apple.enter(fake.code)
        XCTAssertEqual(apple.state, .paired)
        return apple
    }

    private func settle(_ seconds: TimeInterval = 3, until: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if until() { return true }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return until()
    }

    /// A paired helper is told now and then that a tab came to the front,
    /// as Apple's extension tells it; before pairing and after, nothing.
    func testKeepAliveOnlyWhilePaired() async {
        let fake = FakeHelper(code: "246810")
        let apple = ApplePasswords(makeLink: { fake }, keepAliveEvery: 0.02)
        await apple.connect()
        XCTAssertEqual(apple.state, .code)
        try? await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(fake.tabEvents.count, 0, "not while only showing a code")
        await apple.enter("246810")
        XCTAssertEqual(apple.state, .paired)
        let nudged = await settle { fake.tabEvents.count >= 2 }
        XCTAssertTrue(nudged)
        XCTAssertEqual(fake.tabEvents.last?["cmd"] as? Int, 8)
        XCTAssertEqual(fake.tabEvents.last?["event"] as? Int, 1)
        XCTAssertEqual(Set(fake.tabEvents.last?.keys.map { $0 } ?? []), ["cmd", "tabId", "event"], "nothing about a page")
        apple.disconnect()
        let after = fake.tabEvents.count
        try? await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(fake.tabEvents.count, after, "not once disconnected")
    }

    func testWakeChecksAPairedHelperOnly() async {
        let fake = FakeHelper(code: "246810")
        let idle = ApplePasswords(makeLink: { fake })
        idle.woke()
        XCTAssertEqual(fake.tabEvents.count, 0)
        let apple = await paired(fake)
        XCTAssertEqual(fake.tabEvents.count, 0)
        apple.woke()
        XCTAssertEqual(fake.tabEvents.count, 1)
        XCTAssertEqual(apple.state, .paired)
    }

    /// The key is good only with the helper it was made with: once that
    /// helper has gone, the next sign-in box offers to connect again, and
    /// nothing is sent with the old key.
    func testHelperEndingWhilePairedDropsTheKeyAndTheKeepAlive() async {
        let fake = FakeHelper(code: "246810")
        var made = 0
        let apple = await paired(fake, keepAliveEvery: 0.02) { made += 1 }
        fake.onEnd?()
        XCTAssertEqual(apple.state, .idle)
        let names = await apple.logins(for: "accounts.example.test", tab: UUID())
        XCTAssertEqual(names, [])
        XCTAssertEqual(fake.commands, [])
        let events = fake.tabEvents.count
        try? await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(fake.tabEvents.count, events)
        apple.woke()
        XCTAssertEqual(fake.tabEvents.count, events)
        await apple.connect()
        XCTAssertEqual(made, 2, "a new helper, only when Connect is clicked")
        XCTAssertEqual(apple.state, .code)
    }

    /// A helper that no longer knows the session (status 9) drops the
    /// pairing and says to connect again.
    func testInvalidSessionDropsThePairing() async {
        let fake = FakeHelper(code: "246810")
        let apple = await paired(fake)
        fake.status = 9
        let names = await apple.logins(for: "accounts.example.test", tab: UUID())
        XCTAssertEqual(names, [])
        XCTAssertEqual(apple.state, .idle)
        XCTAssertEqual(apple.trouble, "Apple Passwords was disconnected. Connect again to use it.")
        XCTAssertTrue(fake.stopped)
    }

    /// A helper slow to answer, as after a wake, or answering with an error
    /// of its own, is no reason to drop a pairing that still works: the
    /// next question is asked with the same key, and no code (idea 1108).
    func testSlowOrFailedAnswerKeepsThePairing() async {
        let fake = FakeHelper(code: "246810")
        let apple = await paired(fake)
        apple.woke()
        fake.mute = true
        let slow = await apple.logins(for: "accounts.example.test", tab: UUID())
        XCTAssertEqual(slow, [])
        XCTAssertEqual(apple.state, .paired, "a timeout keeps the pairing")
        fake.mute = false
        fake.status = 1
        let failed = await apple.logins(for: "accounts.example.test", tab: UUID())
        XCTAssertEqual(failed, [])
        XCTAssertEqual(apple.state, .paired, "an error of the helper's own keeps the pairing")
        fake.status = nil
        let names = await apple.logins(for: "accounts.example.test", tab: UUID())
        XCTAssertEqual(names.map(\.user), ["ada@example.test"])
        XCTAssertFalse(fake.stopped)
        XCTAssertNil(apple.lastEnd)
    }

    /// Why the last pairing ended is kept, for the line logged when a code
    /// is asked for again (idea 1108): the helper gone, the session dropped
    /// by the helper, or Search letting go.
    func testWhyTheLastPairingEndedIsKept() async {
        let fake = FakeHelper(code: "246810")
        let apple = await paired(fake)
        fake.onEnd?()
        XCTAssertEqual(apple.state, .idle)
        XCTAssertTrue(apple.lastEnd?.why.hasPrefix("Apple's helper ended") == true, apple.lastEnd?.why ?? "nil")
        XCTAssertTrue(apple.lastEnd?.why.contains("state paired") == true, apple.lastEnd?.why ?? "nil")

        let other = FakeHelper(code: "135790")
        let again = await paired(other)
        other.status = 9
        _ = await again.logins(for: "accounts.example.test", tab: UUID())
        XCTAssertEqual(again.lastEnd?.why, "a request failed (status(9))")

        let third = FakeHelper(code: "112233")
        let quit = await paired(third)
        quit.disconnect(because: "Search quit")
        XCTAssertEqual(quit.lastEnd?.why, "Search quit")

        // Only a pairing that was made counts: a code given up on is not one.
        let fourth = FakeHelper(code: "445566")
        let unpaired = ApplePasswords(makeLink: { fourth })
        await unpaired.connect()
        unpaired.disconnect()
        XCTAssertNil(unpaired.lastEnd)
    }

    /// Quitting (or the switch going off) still tells the helper goodbye
    /// and drops the key.
    func testQuitStillDropsTheKey() async {
        let fake = FakeHelper(code: "246810")
        let apple = await paired(fake, keepAliveEvery: 0.02)
        apple.disconnect(because: "Search quit")
        XCTAssertEqual(apple.state, .idle)
        XCTAssertTrue(fake.ended)
        XCTAssertTrue(fake.stopped)
        let names = await apple.logins(for: "accounts.example.test", tab: UUID())
        XCTAssertEqual(names, [])
        let events = fake.tabEvents.count
        try? await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(fake.tabEvents.count, events)
    }

    // MARK: - a pairing that outlives a quit (#1515)

    private final class Pairings: PairingStore {
        var kept: KeptPairing?
        /// False: as a copy built without Search's profile, nowhere to keep it.
        var keychain = true
        func load() -> KeptPairing? { kept }
        func save(_ pairing: KeptPairing) -> Bool {
            guard keychain else { return false }
            kept = pairing
            return true
        }
        func clear() { kept = nil }
    }

    /// A keeper on a socket of its own, in this process, holding `fake`.
    @available(macOS 15.4, *)
    @MainActor
    private final class Keeping {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("k-\(UUID().uuidString.prefix(8))")
        var socket: URL { folder.appendingPathComponent("k.sock") }
        private(set) var ended = false
        var keeper: AppleKeeper!

        /// `installed`: whether Search is still on the Mac.
        init(_ fake: FakeHelper, waits: TimeInterval = 3600, nudgeEvery: TimeInterval = 3600,
             installed: @escaping () -> Bool = { true }) {
            keeper = AppleKeeper(helper: fake, admits: { _ in true }, folder: folder, socket: socket,
                                 waitsForSearch: waits, nudgeEvery: nudgeEvery, installed: installed,
                                 onEnd: { [weak self] in self?.ended = true })
        }

        func link() -> KeeperLink { KeeperLink(socket: socket, admits: { _ in true }, launch: nil) }

        /// `signed`: false as for a keeper whose program an update deleted.
        func found(signed: Bool = true) async -> KeptLink? {
            let link = KeeperLink(socket: socket, admits: { _ in signed }, launch: nil)
            return (try? await link.start()) == nil ? nil : link
        }

        /// `keeps`: Stay connected after Search quits, on unless said.
        func apple(_ pairings: Pairings, keeps: @escaping () -> Bool = { true }) -> ApplePasswords {
            ApplePasswords(makeLink: { self.link() }, pairings: pairings, findKept: { await self.found() }, keeps: keeps)
        }

        deinit { try? FileManager.default.removeItem(at: folder) }
    }

    /// The keeper is started in a session of its own, out of reach of what is
    /// sent to Search's as it goes, with none of Search's open files; its end
    /// is seen and collected.
    func testTheKeeperHasASessionOfItsOwn() async throws {
        let pipe = Pipe()
        _ = fcntl(pipe.fileHandleForReading.fileDescriptor, F_SETFD, 0)
        let child = try KeeperProcess(URL(fileURLWithPath: "/bin/sleep"), ["30"])
        defer { kill(child.pid, SIGKILL) }
        XCTAssertTrue(child.isRunning)
        XCTAssertEqual(getsid(child.pid), child.pid, "a session of its own")
        XCTAssertNotEqual(getsid(child.pid), getsid(0))
        XCTAssertEqual(getpgid(child.pid), child.pid)
        let files = proc_pidinfo(child.pid, PROC_PIDLISTFDS, 0, nil, 0)
        XCTAssertGreaterThan(files, 0)
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: 64)
        let listed = proc_pidinfo(child.pid, PROC_PIDLISTFDS, 0, &fds, Int32(fds.count * MemoryLayout<proc_fdinfo>.size))
        let open = fds.prefix(Int(listed) / MemoryLayout<proc_fdinfo>.size).map(\.proc_fd)
        XCTAssertTrue(open.allSatisfy { $0 <= 2 }, "nothing of Search's open files: \(open)")
        kill(child.pid, SIGTERM)
        let ended = await settle { !child.isRunning }
        XCTAssertTrue(ended)
        XCTAssertEqual(kill(child.pid, 0), -1, "collected, not left a zombie")
        XCTAssertThrowsError(try KeeperProcess(URL(fileURLWithPath: "/nowhere/at/all"), []))
        // Collected with nobody asking whether it runs, however soon it ends.
        let quick = try (0..<20).map { _ in try KeeperProcess(URL(fileURLWithPath: "/usr/bin/true"), []).pid }
        let collected = await settle { quick.allSatisfy { kill($0, 0) == -1 } }
        XCTAssertTrue(collected)
    }

    /// The child starts with no signal ignored or held back, whatever Search
    /// does with its own, and is in Search's login session all the same, so a
    /// logout reaches it.
    func testTheKeeperIgnoresNoSignalAndStaysInTheLoginSession() async throws {
        let was = signal(SIGUSR1, SIG_IGN)
        defer { signal(SIGUSR1, was) }
        let child = try KeeperProcess(URL(fileURLWithPath: "/bin/sleep"), ["30"])
        defer { if child.isRunning { kill(child.pid, SIGKILL) } }
        var mine = auditinfo_addr(), its = auditpinfo_addr()
        XCTAssertEqual(getaudit_addr(&mine, Int32(MemoryLayout<auditinfo_addr>.size)), 0)
        its.ap_pid = child.pid
        if auditon(A_GETPINFO_ADDR, &its, Int32(MemoryLayout<auditpinfo_addr>.size)) == 0 {
            XCTAssertEqual(its.ap_asid, mine.ai_asid)
        }
        kill(child.pid, SIGUSR1)
        let ended = await settle { !child.isRunning }
        XCTAssertTrue(ended, "a signal Search ignores ends it")
    }

    /// The log tells a keeper that ended by itself (its socket gone with it)
    /// from one killed or crashed (its socket left behind).
    @available(macOS 15.4, *)
    @MainActor
    func testALostPairingSaysHowItsKeeperWent() async {
        let gone = Keeping(FakeHelper(code: "1"))
        XCTAssertTrue(UnixSocket.silence(gone.socket).contains("ended by itself"))
        // As a killed keeper leaves it: bound, and nobody listening.
        let fd = AgentControl.listen(folder: gone.folder, socket: gone.socket)
        XCTAssertNotNil(fd)
        if let fd { close(fd) }
        XCTAssertTrue(UnixSocket.silence(gone.socket).contains("killed, or crashed"))
        unlink(gone.socket.path)

        let lost = { ApplePasswords.lost(found: $0, holds: $1, helper: "a", silence: { "silent" }) }
        XCTAssertEqual(lost(false, nil), "silent")
        XCTAssertTrue(lost(true, nil).contains("didn't say"))
        XCTAssertTrue(lost(true, "b").contains("another helper"))
        XCTAssertTrue(lost(true, "a").contains("couldn't prove"))

        // And the pick-up says it: the pairing's keeper gone meanwhile.
        let kept = Keeping(FakeHelper(code: "246810"))
        _ = await kept.keeper.start()
        let pairings = Pairings()
        let first = kept.apple(pairings)
        await first.connect()
        await first.enter("246810")
        first.quitting()
        let next = ApplePasswords(makeLink: { kept.link() }, pairings: pairings, findKept: { nil },
                                  silence: { "no keeper runs, killed" }, keeps: { true })
        await next.resume()
        XCTAssertEqual(next.lostKept, "no keeper runs, killed")
        XCTAssertEqual(next.state, .idle)
        XCTAssertNil(pairings.kept)
        kept.keeper.end("test over")
    }

    /// Paired, Search quits and starts again: the helper is the same one,
    /// still held, and the next Search goes on with the pairing, no code
    /// asked for. Disconnect then ends the keeper and the helper, and
    /// forgets the pairing.
    @available(macOS 15.4, *)
    @MainActor
    func testPairingOutlivesAQuit() async {
        let fake = FakeHelper(code: "246810")
        let kept = Keeping(fake)
        let started = await kept.keeper.start()
        XCTAssertTrue(started)
        let pairings = Pairings()
        let first = kept.apple(pairings)
        await first.connect()
        await first.enter("246810")
        XCTAssertEqual(first.state, .paired, first.trouble ?? "")
        XCTAssertEqual(pairings.kept?.helper, kept.keeper.helperID)
        let keeping = await settle { kept.keeper.keeping }
        XCTAssertTrue(keeping, "the keeper is told to outlive Search")

        first.quitting()
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertFalse(kept.ended, "the keeper goes on")
        XCTAssertFalse(fake.stopped, "and so does the helper")
        XCTAssertFalse(fake.ended, "never told goodbye")
        XCTAssertNotNil(pairings.kept)

        let second = kept.apple(pairings)
        await second.resume()
        XCTAssertEqual(second.state, .paired, "no code asked for")
        XCTAssertEqual(fake.handshakes, 1)
        let names = await second.logins(for: "accounts.example.test", tab: UUID())
        XCTAssertEqual(names.map(\.user), ["ada@example.test"])

        second.disconnect()
        let ended = await settle { kept.ended }
        XCTAssertTrue(ended)
        XCTAssertTrue(fake.ended)
        XCTAssertTrue(fake.stopped)
        XCTAssertNil(pairings.kept)
    }

    /// A kept pairing has no time limit (Drice, 3 Dec: re-typing the code
    /// is the pain): Search away, the keeper waits with no timer, and goes
    /// on through quit after quit until the pairing is let go.
    @available(macOS 15.4, *)
    @MainActor
    func testAKeptPairingHasNoTimeLimit() async {
        let fake = FakeHelper(code: "246810")
        let kept = Keeping(fake, waits: 0.3)
        let started = await kept.keeper.start()
        XCTAssertTrue(started)
        let pairings = Pairings()
        let first = kept.apple(pairings)
        await first.connect()
        await first.enter("246810")
        XCTAssertEqual(first.state, .paired, first.trouble ?? "")
        _ = await settle { kept.keeper.keeping }

        var last = first
        for round in 1...3 {
            last.quitting()
            // Far past the 0.3 s a keeper not yet kept waits.
            try? await Task.sleep(nanoseconds: 800_000_000)
            XCTAssertFalse(kept.ended, "round \(round): kept past the quit")
            XCTAssertFalse(kept.keeper.waitsWithALimit, "round \(round): no timer once kept")
            let next = kept.apple(pairings)
            await next.resume()
            XCTAssertEqual(next.state, .paired, "round \(round): no code")
            last = next
        }
        XCTAssertEqual(fake.handshakes, 1, "one code for all of them")
        last.disconnect()
        let ended = await settle { kept.ended }
        XCTAssertTrue(ended, "let go: the keeper ends")
        XCTAssertTrue(fake.stopped, "and the helper with it")
        XCTAssertNil(pairings.kept)
    }

    /// Search moved to the Trash: the keeper, holding the helper for it,
    /// ends once it finds Search gone twice in a row (not just mid-update).
    @available(macOS 15.4, *)
    @MainActor
    func testAKeeperEndsOnceSearchIsGone() async {
        let fake = FakeHelper(code: "246810")
        var there = true
        var asked = 0
        let kept = Keeping(fake, nudgeEvery: 0.15, installed: { asked += 1; return there })
        let started = await kept.keeper.start()
        XCTAssertTrue(started)
        let pairings = Pairings()
        let apple = kept.apple(pairings)
        await apple.connect()
        await apple.enter("246810")
        _ = await settle { kept.keeper.keeping }
        apple.quitting()
        let checked = await settle { asked >= 2 }
        XCTAssertTrue(checked, "asked while Search is away")
        XCTAssertFalse(kept.ended, "Search still there")
        there = false
        let ended = await settle { kept.ended }
        XCTAssertTrue(ended, "Search gone: the keeper ends")
        XCTAssertTrue(fake.stopped)
    }

    /// A keeper whose socket file is deleted, or replaced by another's,
    /// can't be told to stop any more: it ends at its next keep-alive, and
    /// leaves a replacement where it is.
    @available(macOS 15.4, *)
    @MainActor
    func testAKeeperWhoseSocketIsGoneEnds() async throws {
        for how in ["deleted", "replaced"] {
            let fake = FakeHelper(code: "246810")
            let kept = Keeping(fake, nudgeEvery: 0.15)
            let started = await kept.keeper.start()
            XCTAssertTrue(started, how)
            let pairings = Pairings()
            let apple = kept.apple(pairings)
            await apple.connect()
            await apple.enter("246810")
            _ = await settle { kept.keeper.keeping }
            apple.quitting()
            XCTAssertTrue(kept.keeper.socketIsOurs(), how)
            try? await Task.sleep(nanoseconds: 400_000_000)
            XCTAssertFalse(kept.ended, "\(how): its socket still there")
            unlink(kept.socket.path)
            var other: Int32 = -1
            if how == "replaced" {
                other = try XCTUnwrap(AgentControl.listen(folder: kept.folder, socket: kept.socket))
            }
            let ended = await settle { kept.ended }
            XCTAssertTrue(ended, how)
            XCTAssertTrue(fake.stopped, how)
            if how == "replaced" {
                XCTAssertNotNil(AppleKeeper.identity(of: kept.socket), "the other socket is left alone")
                close(other)
            }
        }
    }

    /// A keeper still running with no pairing kept for it (its Search
    /// crashed before saying) is let go by the next Search: it would
    /// otherwise wait with no time limit.
    @available(macOS 15.4, *)
    @MainActor
    func testAKeeperWithNothingKeptIsLetGo() async {
        let fake = FakeHelper(code: "246810")
        let kept = Keeping(fake)
        let started = await kept.keeper.start()
        XCTAssertTrue(started)
        guard let link = await kept.found() else { return XCTFail("no keeper") }
        link.keep(Data(repeating: 3, count: 32))
        link.detach()
        try? await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertFalse(kept.ended)
        let next = kept.apple(Pairings())
        await next.resume()
        XCTAssertEqual(next.state, .idle)
        let ended = await settle { kept.ended }
        XCTAssertTrue(ended)
        XCTAssertTrue(fake.stopped)
    }

    /// A keeper no Search ever reaches (the one that started it gave up
    /// waiting, or quit) ends with its helper after the same wait.
    @available(macOS 15.4, *)
    @MainActor
    func testAKeeperNoSearchReachesEnds() async {
        let fake = FakeHelper(code: "246810")
        let kept = Keeping(fake, waits: 0.3)
        let started = await kept.keeper.start()
        XCTAssertTrue(started)
        let ended = await settle { kept.ended }
        XCTAssertTrue(ended)
        XCTAssertTrue(fake.stopped)
    }

    /// A new pairing with a keeper that already keeps one (Connect chosen
    /// before the pick-up) gives it the new secret, which the next Search
    /// then asks it to prove.
    @available(macOS 15.4, *)
    @MainActor
    func testANewPairingGivesTheKeeperItsSecret() async {
        let kept = Keeping(FakeHelper(code: "246810"))
        _ = await kept.keeper.start()
        let old = Data(repeating: 1, count: 32), new = Data(repeating: 2, count: 32)
        for secret in [old, new] {
            guard let link = await kept.found() else { return XCTFail("no keeper") }
            link.keep(secret)
            try? await Task.sleep(nanoseconds: 100_000_000)
            link.detach()
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        guard let next = await kept.found() else { return XCTFail("no keeper") }
        let holds = await next.identified(within: 3)
        XCTAssertEqual(holds, kept.keeper.helperID)
        XCTAssertTrue(next.proves(new))
        XCTAssertFalse(next.proves(old))
        next.stop()
    }

    /// Updated: the keeper runs the Search from before the update, whose
    /// files the update moved aside and deleted, so its signature can't be
    /// checked any more. The next Search still knows it, by what the Search
    /// that paired gave it, and goes on with no code.
    @available(macOS 15.4, *)
    @MainActor
    func testAKeeperFromBeforeAnUpdateIsStillKnown() async {
        let fake = FakeHelper(code: "246810")
        let kept = Keeping(fake)
        let started = await kept.keeper.start()
        XCTAssertTrue(started)
        let pairings = Pairings()
        let first = kept.apple(pairings)
        await first.connect()
        await first.enter("246810")
        XCTAssertEqual(first.state, .paired)
        _ = await settle { kept.keeper.keeping }
        first.quitting()

        let updated = ApplePasswords(makeLink: { kept.link() }, pairings: pairings,
                                     findKept: { await kept.found(signed: false) }, keeps: { true })
        await updated.resume()
        XCTAssertEqual(updated.state, .paired, "no code asked for after an update")
        XCTAssertEqual(fake.handshakes, 1)
        updated.disconnect()
    }

    /// Something at the keeper's socket that can't prove it holds the
    /// secret kept with the pairing is never taken for the keeper: nothing
    /// is picked up, the pairing is forgotten, and it is told to end.
    @available(macOS 15.4, *)
    @MainActor
    func testAKeeperThatCantProveItselfIsNotTrusted() async {
        let fake = FakeHelper(code: "246810")
        let kept = Keeping(fake)
        let started = await kept.keeper.start()
        XCTAssertTrue(started)
        let pairings = Pairings()
        let first = kept.apple(pairings)
        await first.connect()
        await first.enter("246810")
        _ = await settle { kept.keeper.keeping }
        first.quitting()
        guard let saved = pairings.kept else { return XCTFail("not kept") }
        pairings.kept = KeptPairing(helper: saved.helper, tid: saved.tid, base64: saved.base64, secret: saved.secret,
                                    fillsCodes: saved.fillsCodes, keeper: Data(repeating: 7, count: 32))

        let next = ApplePasswords(makeLink: { kept.link() }, pairings: pairings,
                                  findKept: { await kept.found(signed: false) }, keeps: { true })
        await next.resume()
        XCTAssertEqual(next.state, .idle)
        XCTAssertNil(pairings.kept)
        let ended = await settle { kept.ended }
        XCTAssertTrue(ended)
    }

    /// Connect chosen while the kept pairing is still being picked up waits
    /// for it: the same helper, no second pairing, no code.
    @available(macOS 15.4, *)
    @MainActor
    func testConnectWaitsForThePickUp() async {
        let fake = FakeHelper(code: "246810")
        let kept = Keeping(fake)
        let started = await kept.keeper.start()
        XCTAssertTrue(started)
        let pairings = Pairings()
        let first = kept.apple(pairings)
        await first.connect()
        await first.enter("246810")
        _ = await settle { kept.keeper.keeping }
        first.quitting()

        let second = kept.apple(pairings)
        async let picking: Void = second.resume()
        await Task.yield()
        await second.connect()
        await picking
        XCTAssertEqual(second.state, .paired)
        XCTAssertNil(second.trouble)
        XCTAssertEqual(fake.handshakes, 1)
        second.disconnect()
    }

    /// Connect finding a keeper it can't vouch for (one an update left
    /// running, its pairing given up): that keeper is told to end and a new
    /// one started, rather than Connect failing until a restart.
    @available(macOS 15.4, *)
    @MainActor
    func testConnectEndsAKeeperItCantVouchFor() async {
        let stale = Keeping(FakeHelper(code: "111111"))
        let staleStarted = await stale.keeper.start()
        XCTAssertTrue(staleStarted)
        let fresh = FakeHelper(code: "246810")
        var started: AppleKeeper?
        var asked = 0
        let link = KeeperLink(socket: stale.socket, admits: { _ in asked += 1; return asked > 1 }, launch: {
            let keeper = AppleKeeper(helper: fresh, admits: { _ in true }, folder: stale.folder, socket: stale.socket,
                                     onEnd: {})
            started = keeper
            Task { @MainActor in _ = await keeper.start() }
            return { true }
        })
        let apple = ApplePasswords(makeLink: { link })
        await apple.connect()
        XCTAssertTrue(stale.ended, "the keeper it couldn't vouch for ended")
        XCTAssertNotNil(started, "a new one started")
        XCTAssertEqual(apple.state, .code)
        apple.disconnect()
    }

    /// Search quits before it got to picking the kept pairing up (or holds
    /// none at all): the pairing is left for the next one, not forgotten.
    @available(macOS 15.4, *)
    @MainActor
    func testAQuitBeforeThePickUpKeepsThePairing() async {
        let pairings = Pairings()
        pairings.kept = KeptPairing(helper: "h", tid: "0x80", base64: false, secret: Data(repeating: 1, count: 32), fillsCodes: false,
                                  keeper: Data(repeating: 2, count: 32))
        let idle = ApplePasswords(makeLink: { throw ApplePasswordsError.gone }, pairings: pairings, findKept: { nil })
        idle.quitting()
        XCTAssertNotNil(pairings.kept)
    }

    /// A pairing kept for a helper that is gone (the Mac restarted, the
    /// helper ended): forgotten, nothing pretends to be paired, and a keeper
    /// holding some other helper is let go.
    @available(macOS 15.4, *)
    @MainActor
    func testKeptPairingOfAGoneHelperIsForgotten() async {
        let lost = KeptPairing(helper: "gone", tid: "0x80", base64: false, secret: Data(repeating: 1, count: 32), fillsCodes: false,
                                  keeper: Data(repeating: 2, count: 32))
        let pairings = Pairings()
        pairings.kept = lost
        let nobody = ApplePasswords(makeLink: { throw ApplePasswordsError.gone }, pairings: pairings, findKept: { nil })
        await nobody.resume()
        XCTAssertEqual(nobody.state, .idle)
        XCTAssertNil(pairings.kept)

        let fake = FakeHelper(code: "246810")
        let kept = Keeping(fake)
        let started = await kept.keeper.start()
        XCTAssertTrue(started)
        pairings.kept = lost
        let other = kept.apple(pairings)
        await other.resume()
        XCTAssertEqual(other.state, .idle)
        XCTAssertNil(pairings.kept)
        let ended = await settle { kept.ended }
        XCTAssertTrue(ended, "a keeper whose helper nobody is paired with ends")
    }

    /// Nowhere to keep the pairing (a copy built without Search's profile):
    /// the keeper ends with Search, as a pairing always did.
    @available(macOS 15.4, *)
    @MainActor
    func testWithoutAKeychainThePairingEndsWithSearch() async {
        let fake = FakeHelper(code: "246810")
        let kept = Keeping(fake)
        let started = await kept.keeper.start()
        XCTAssertTrue(started)
        let pairings = Pairings()
        pairings.keychain = false
        let apple = kept.apple(pairings)
        await apple.connect()
        await apple.enter("246810")
        XCTAssertEqual(apple.state, .paired)
        XCTAssertFalse(kept.keeper.keeping)
        apple.quitting()
        let ended = await settle { kept.ended }
        XCTAssertTrue(ended)
        XCTAssertTrue(fake.stopped)
    }

    /// Stay connected after Search quits set to No, as it is unless chosen:
    /// the helper is Search's own child, no keeper is started, and a pairing
    /// made through one anyway is neither kept nor left running at the quit.
    @available(macOS 15.4, *)
    @MainActor
    func testWithStayConnectedOffNoKeeperOutlivesSearch() async {
        // A KeeperLink's socket is in Search's folder: the test world's.
        TestWorld.enter()
        let program = URL(fileURLWithPath: "/usr/bin/true")
        XCTAssertTrue(ApplePasswords.link(to: program, kept: false) is HelperLink)
        XCTAssertTrue(ApplePasswords.link(to: program, kept: true) is KeeperLink)

        let fake = FakeHelper(code: "246810")
        let kept = Keeping(fake)
        let started = await kept.keeper.start()
        XCTAssertTrue(started)
        let pairings = Pairings()
        let apple = kept.apple(pairings, keeps: { false })
        await apple.connect()
        await apple.enter("246810")
        XCTAssertEqual(apple.state, .paired)
        XCTAssertNil(pairings.kept, "nothing kept")
        XCTAssertFalse(apple.kept)
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertFalse(kept.keeper.keeping)
        apple.quitting()
        let ended = await settle { kept.ended }
        XCTAssertTrue(ended, "ends with Search")
        XCTAssertTrue(fake.stopped)
    }

    /// Switched off while paired, or before the next Search: the keeper
    /// ends with Search, or as the next one starts, and the pairing is
    /// forgotten.
    @available(macOS 15.4, *)
    @MainActor
    func testSwitchedOffTheKeeperEnds() async {
        for when in ["paired", "next launch"] {
            let fake = FakeHelper(code: "246810")
            let kept = Keeping(fake)
            let started = await kept.keeper.start()
            XCTAssertTrue(started)
            let pairings = Pairings()
            var chosen = true
            let first = kept.apple(pairings, keeps: { chosen })
            await first.connect()
            await first.enter("246810")
            XCTAssertNotNil(pairings.kept, when)
            _ = await settle { kept.keeper.keeping }
            if when == "paired" {
                chosen = false
                first.quitting()
            } else {
                first.quitting()
                try? await Task.sleep(nanoseconds: 100_000_000)
                XCTAssertFalse(kept.ended, when)
                let next = kept.apple(pairings, keeps: { false })
                await next.resume()
                XCTAssertEqual(next.state, .idle, when)
            }
            let ended = await settle { kept.ended }
            XCTAssertTrue(ended, when)
            XCTAssertTrue(fake.stopped, when)
            XCTAssertNil(pairings.kept, when)
        }
    }

    /// While Search is away the keeper gives the helper the keep-alive
    /// Search would (#1122), and stops once a Search is back.
    @available(macOS 15.4, *)
    @MainActor
    func testTheKeeperKeepsTheHelperAwakeWhileSearchIsAway() async {
        let fake = FakeHelper(code: "246810")
        let kept = Keeping(fake, nudgeEvery: 0.2)
        let started = await kept.keeper.start()
        XCTAssertTrue(started)
        let pairings = Pairings()
        let first = kept.apple(pairings)
        await first.connect()
        await first.enter("246810")
        XCTAssertEqual(first.state, .paired, first.trouble ?? "")
        _ = await settle { kept.keeper.keeping }
        try? await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(fake.tabEvents.count, 0, "not while Search is there")

        first.quitting()
        let nudged = await settle { fake.tabEvents.count >= 2 }
        XCTAssertTrue(nudged, "nudged while Search is away")
        XCTAssertEqual(Set(fake.tabEvents.last?.keys.map { $0 } ?? []), ["cmd", "tabId", "event"], "nothing about a page")

        let second = kept.apple(pairings)
        await second.resume()
        XCTAssertEqual(second.state, .paired)
        try? await Task.sleep(nanoseconds: 100_000_000)
        let back = fake.tabEvents.count
        try? await Task.sleep(nanoseconds: 600_000_000)
        XCTAssertEqual(fake.tabEvents.count, back, "not once a Search is back")
        second.disconnect(because: "test")
    }

    /// Stay connected switched while paired reaches the keeper at once:
    /// off, it ends with this Search and the pairing is forgotten; on
    /// again, the pairing is kept again.
    @available(macOS 15.4, *)
    @MainActor
    func testStayConnectedSwitchedWhilePairedReachesTheKeeper() async {
        let fake = FakeHelper(code: "246810")
        let kept = Keeping(fake)
        let started = await kept.keeper.start()
        XCTAssertTrue(started)
        let pairings = Pairings()
        var chosen = true
        let apple = kept.apple(pairings, keeps: { chosen })
        await apple.connect()
        await apple.enter("246810")
        XCTAssertEqual(apple.state, .paired, apple.trouble ?? "")
        _ = await settle { kept.keeper.keeping }

        chosen = false
        apple.keepChanged()
        let released = await settle { !kept.keeper.keeping }
        XCTAssertTrue(released, "off: the keeper ends with this Search")
        XCTAssertNil(pairings.kept)
        XCTAssertFalse(apple.kept)
        XCTAssertEqual(apple.state, .paired, "still paired until Search quits")

        chosen = true
        apple.keepChanged()
        let again = await settle { kept.keeper.keeping }
        XCTAssertTrue(again, "on again: kept again")
        XCTAssertNotNil(pairings.kept)
        XCTAssertTrue(apple.kept)
        apple.disconnect(because: "test")
        let ended = await settle { kept.ended }
        XCTAssertTrue(ended)
    }

    /// Stay connected turned on after pairing through Search's own helper
    /// (as Connect does with the switch off): that helper can't be handed
    /// to a keeper, so the pairing still ends with Search. Settings says so
    /// rather than reading as kept, and Connect again pairs through a
    /// keeper, which then outlives the quit (reported by email, 8 Dec:
    /// "disconnecting even after Stay connected is turned on").
    @available(macOS 15.4, *)
    @MainActor
    func testStayConnectedTurnedOnAfterPairingSaysSoAndConnectAgainKeepsIt() async {
        let own = FakeHelper(code: "135790")
        let fake = FakeHelper(code: "246810")
        let kept = Keeping(fake)
        let started = await kept.keeper.start()
        XCTAssertTrue(started)
        let pairings = Pairings()
        var chosen = false
        // As ApplePasswords.link(to:kept:) chooses: a keeper only with the switch on.
        func make() -> ApplePasswords {
            ApplePasswords(makeLink: { chosen ? kept.link() as AppleLink : own }, pairings: pairings,
                           findKept: { await kept.found() }, keeps: { chosen })
        }
        let apple = make()
        await apple.connect()
        await apple.enter("135790")
        XCTAssertEqual(apple.state, .paired, apple.trouble ?? "")
        XCTAssertFalse(apple.keptFromNextConnect, "switch off: nothing to say")

        chosen = true
        apple.keepChanged()
        XCTAssertFalse(apple.kept, "Search's own helper can't be kept")
        XCTAssertNil(pairings.kept)
        XCTAssertTrue(apple.keptFromNextConnect, "Settings says this pairing still ends with Search")
        let detail = ApplePasswordsCard.connectedDetail(kept: false, fromNextConnect: true, fillsPasswords: true)
        XCTAssertTrue(detail.hasPrefix("Until Search quits"))
        XCTAssertTrue(detail.contains("Connect again"))

        await apple.reconnect()
        XCTAssertTrue(own.stopped, "Search's own helper let go")
        XCTAssertEqual(apple.state, .code, apple.trouble ?? "")
        await apple.enter("246810")
        XCTAssertEqual(apple.state, .paired, apple.trouble ?? "")
        XCTAssertTrue(apple.kept)
        XCTAssertNotNil(pairings.kept)
        XCTAssertFalse(apple.keptFromNextConnect)
        let keeping = await settle { kept.keeper.keeping }
        XCTAssertTrue(keeping)

        apple.quitting()
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertFalse(kept.ended, "the keeper outlives the quit")
        let next = make()
        await next.resume()
        XCTAssertEqual(next.state, .paired, "no code at the next launch")
        XCTAssertEqual(fake.handshakes, 1)
        next.disconnect()
        let ended = await settle { kept.ended }
        XCTAssertTrue(ended)
    }

    /// The next Search reaching the keeper while the last one is still
    /// connected (quitting, not yet gone): the keeper takes one Search at a
    /// time and turns it away. The pairing is asked for again until the last
    /// one lets go, not forgotten with its keeper ended.
    @available(macOS 15.4, *)
    @MainActor
    func testAPickUpTurnedAwayWhileTheLastSearchQuitsIsTriedAgain() async {
        let fake = FakeHelper(code: "246810")
        let kept = Keeping(fake)
        let started = await kept.keeper.start()
        XCTAssertTrue(started)
        let pairings = Pairings()
        let first = kept.apple(pairings)
        await first.connect()
        await first.enter("246810")
        XCTAssertEqual(first.state, .paired, first.trouble ?? "")
        _ = await settle { kept.keeper.keeping }

        let second = kept.apple(pairings)
        async let picking: Void = second.resume()
        // The first still holds the keeper for a moment, then quits.
        try? await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertNotNil(pairings.kept, "not forgotten while the last Search is letting go")
        first.quitting()
        await picking
        XCTAssertEqual(second.state, .paired, "picked up once the last Search let go")
        XCTAssertNotNil(pairings.kept)
        XCTAssertFalse(kept.ended)
        XCTAssertEqual(fake.handshakes, 1)
        second.disconnect()
        let ended = await settle { kept.ended }
        XCTAssertTrue(ended)
    }

    /// Apple Passwords, or Stay connected, turned off in Settings while the
    /// last Search's pairing is being picked up: the pick-up doesn't pair
    /// anyway. The kept pairing is forgotten and its keeper ended.
    @available(macOS 15.4, *)
    @MainActor
    func testTurnedOffDuringThePickUpPairsNothing() async {
        TestWorld.enter()
        for which in ["Apple Passwords", "Stay connected"] {
            let prefs = Preferences()
            prefs.applePasswords = true
            prefs.appleStaysConnected = true
            defer { prefs.applePasswords = false; prefs.appleStaysConnected = false }
            let fake = FakeHelper(code: "246810")
            let kept = Keeping(fake)
            let started = await kept.keeper.start()
            XCTAssertTrue(started, which)
            let pairings = Pairings()
            let first = kept.apple(pairings)
            await first.connect()
            await first.enter("246810")
            _ = await settle { kept.keeper.keeping }
            first.quitting()

            let second = ApplePasswords(makeLink: { kept.link() }, prefs: prefs, pairings: pairings, findKept: {
                try? await Task.sleep(nanoseconds: 300_000_000)
                return await kept.found()
            })
            async let picking: Void = second.resume()
            let pending = await settle { second.pickingUp }
            XCTAssertTrue(pending, which)
            if which == "Apple Passwords" { prefs.applePasswords = false } else { prefs.appleStaysConnected = false }
            await picking
            XCTAssertEqual(second.state, .idle, which)
            XCTAssertNil(pairings.kept, which)
            let ended = await settle { kept.ended }
            XCTAssertTrue(ended, "\(which): the keeper let go")
            XCTAssertTrue(fake.stopped, which)
        }
    }

    /// A keeper connection that timed out without an answer is closed
    /// before the pick-up asks again: left open, it would hold the keeper,
    /// which takes one Search at a time, and every retry would be refused.
    @available(macOS 15.4, *)
    @MainActor
    func testAPickUpClosesAConnectionThatTimedOutBeforeAskingAgain() async throws {
        let fake = FakeHelper(code: "246810")
        let kept = Keeping(fake)
        let started = await kept.keeper.start()
        XCTAssertTrue(started)
        let pairings = Pairings()
        let first = kept.apple(pairings)
        await first.connect()
        await first.enter("246810")
        _ = await settle { kept.keeper.keeping }
        first.quitting()

        // Something that takes the connection and never answers.
        let silent = kept.folder.appendingPathComponent("silent.sock")
        let listener = try XCTUnwrap(AgentControl.listen(folder: kept.folder, socket: silent))
        defer { close(listener) }
        var taken: Int32 = -1
        var closedByPeer = false
        let accepting = DispatchSource.makeReadSource(fileDescriptor: listener, queue: .main)
        var reading: DispatchSourceRead?
        accepting.setEventHandler {
            taken = accept(listener, nil, nil)
            guard taken >= 0 else { return }
            let source = DispatchSource.makeReadSource(fileDescriptor: taken, queue: .main)
            source.setEventHandler {
                var byte = [UInt8](repeating: 0, count: 4096)
                if recv(taken, &byte, byte.count, 0) == 0 { closedByPeer = true; source.cancel() }
            }
            source.resume()
            reading = source
        }
        accepting.resume()
        defer { accepting.cancel(); reading?.cancel(); if taken >= 0 { close(taken) } }

        var asked = 0
        let second = ApplePasswords(makeLink: { kept.link() }, pairings: pairings, findKept: {
            asked += 1
            if asked == 1 {
                let link = KeeperLink(socket: silent, admits: { _ in true }, launch: nil)
                return (try? await link.start()) == nil ? nil : link
            }
            return await kept.found()
        }, keeps: { true }, identifyWithin: 0.3)
        await second.resume()
        XCTAssertTrue(closedByPeer, "the connection that timed out was closed")
        XCTAssertEqual(second.state, .paired, "then picked up")
        XCTAssertFalse(kept.ended)
        second.disconnect()
        _ = await settle { kept.ended }
    }

    /// Connect waiting on the pick-up, then cancelled (the card's Cancel):
    /// a pick-up that then fails doesn't go on to start a helper and show a
    /// code with no card left to type it into.
    @available(macOS 15.4, *)
    @MainActor
    func testACancelledConnectWaitingOnThePickUpStartsNothing() async {
        let pairings = Pairings()
        pairings.kept = KeptPairing(helper: "h", tid: "0x80", base64: false, secret: Data(repeating: 1, count: 32),
                                    fillsCodes: false, keeper: Data(repeating: 2, count: 32))
        var made = 0
        let apple = ApplePasswords(makeLink: { made += 1; return FakeHelper(code: "246810") }, pairings: pairings, findKept: {
            try? await Task.sleep(nanoseconds: 300_000_000)
            return nil
        }, keeps: { true })
        async let picking: Void = apple.resume()
        let pending = await settle { apple.pickingUp }
        XCTAssertTrue(pending)
        async let connecting: Void = apple.connect()
        try? await Task.sleep(nanoseconds: 50_000_000)
        apple.disconnect()
        await picking
        await connecting
        XCTAssertEqual(made, 0, "no helper started")
        XCTAssertEqual(apple.state, .idle)
    }

    /// A pairing card cancelled while the last Search's pairing is still
    /// being picked up (Connect waits on the pick-up) has nothing to let
    /// go: the kept pairing isn't forgotten under the pick-up, nor its
    /// keeper ended.
    @available(macOS 15.4, *)
    @MainActor
    func testACancelDuringThePickUpKeepsTheKeptPairing() async {
        let fake = FakeHelper(code: "246810")
        let kept = Keeping(fake)
        let started = await kept.keeper.start()
        XCTAssertTrue(started)
        let pairings = Pairings()
        let first = kept.apple(pairings)
        await first.connect()
        await first.enter("246810")
        _ = await settle { kept.keeper.keeping }
        first.quitting()

        // A pick-up that takes a moment, as finding the keeper can.
        let second = ApplePasswords(makeLink: { kept.link() }, pairings: pairings, findKept: {
            try? await Task.sleep(nanoseconds: 300_000_000)
            return await kept.found()
        }, keeps: { true })
        async let picking: Void = second.resume()
        let pending = await settle { second.pickingUp }
        XCTAssertTrue(pending)
        second.disconnect()
        await picking
        XCTAssertEqual(second.state, .paired, "picked up, no code")
        XCTAssertNotNil(pairings.kept)
        XCTAssertFalse(kept.ended)
        second.disconnect()
        let ended = await settle { kept.ended }
        XCTAssertTrue(ended)
    }

    /// A process not signed as Search is closed at once: it isn't told even
    /// which helper the keeper holds, and the keeper goes on for Search.
    /// The socket's folder is the user's alone.
    @available(macOS 15.4, *)
    @MainActor
    func testTheKeeperTalksOnlyToSearch() async throws {
        let fake = FakeHelper(code: "246810")
        let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("k-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: folder) }
        let socket = folder.appendingPathComponent("k.sock")
        let keeper = AppleKeeper(helper: fake, admits: { _ in false }, folder: folder, socket: socket, onEnd: {})
        let started = await keeper.start()
        XCTAssertTrue(started)
        let mode = try FileManager.default.attributesOfItem(atPath: folder.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o700)

        let other = KeeperLink(socket: socket, admits: { _ in true }, launch: nil)
        try? await other.start()
        let told = await other.identified(within: 2)
        XCTAssertNil(told, "closed before a word")
        XCTAssertFalse(keeper.ended, "and the keeper goes on")
        keeper.end("test")
    }

    func testHelperThatWontRunSaysSo() async {
        let apple = ApplePasswords(makeLink: { throw ApplePasswords.Unavailable(errorDescription: "Apple's Passwords helper isn't on this Mac") })
        await apple.connect()
        XCTAssertEqual(apple.state, .idle)
        XCTAssertEqual(apple.trouble, "Apple's Passwords helper isn't on this Mac")
    }

    func testOldHelperIsRefused() async {
        let fake = FakeHelper(code: "246810")
        fake.sessionVersion = 0
        let apple = ApplePasswords(makeLink: { fake })
        await apple.connect()
        XCTAssertEqual(apple.state, .idle)
        XCTAssertEqual(fake.handshakes, 0)
    }

    // MARK: - over a real pipe, against a made-up helper in node

    @available(macOS 15.4, *)
    func testOverAPipeAgainstAnIndependentHelper() async throws {
        guard let node = ["/opt/homebrew/bin/node", "/usr/local/bin/node", "/usr/bin/node"]
            .first(where: { FileManager.default.isExecutableFile(atPath: $0) })
        else { throw XCTSkip("node isn't installed") }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("apw-node-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let script = folder.appendingPathComponent("helper.js")
        try NodeHelper.source.write(to: script, atomically: true, encoding: .utf8)
        let launcher = folder.appendingPathComponent("helper")
        try "#!/bin/sh\nexec \(node) \(script.path) \"$@\"\n".write(to: launcher, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: launcher.path)

        for base64 in [false, true] {
            setenv("APW_FAKE_BASE64", base64 ? "1" : "0", 1)
            let apple = ApplePasswords(makeLink: { HelperLink(program: launcher) })
            await apple.connect()
            XCTAssertEqual(apple.state, .code, "base64 \(base64): \(apple.trouble ?? "")")
            await apple.enter("314159")
            XCTAssertEqual(apple.state, .paired, "base64 \(base64): \(apple.trouble ?? "")")
            let names = await apple.logins(for: "www.example.test", tab: UUID())
            XCTAssertEqual(names.map(\.user), ["ada@example.test", "bob@example.test"])
            let found = await apple.password(for: "bob@example.test", host: "www.example.test", tab: UUID())
            XCTAssertEqual(found?.password, "another-made-up-one")
            let codes = await apple.codes(for: "www.example.test", tab: UUID())
            XCTAssertEqual(codes.map(\.user), ["ada@example.test"])
            let code = await apple.code(of: codes[0], host: "www.example.test", tab: UUID())
            XCTAssertEqual(code, "135790")
            apple.disconnect()
        }
        unsetenv("APW_FAKE_BASE64")
    }
}

/// A helper made up in Swift: it pairs with `code`, keeps one account, and
/// says what it was asked. The server's side of SRP-6a: B = kv + gᵇ,

/// The code asked for where it is needed (Drice, 24 Oct): nothing runs the
/// helper until you choose Connect, and the code goes into a card under the
/// sign-in box instead of Settings, which goes once paired.
@MainActor
final class ApplePairingTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() { _ = NSApplication.shared }

    func testNothingRunsUntilAsked() async {
        var made = 0
        let fake = FakeHelper(code: "246810")
        let apple = ApplePasswords(makeLink: { made += 1; return fake })
        // Asking for names unpaired, or a password, never starts a pairing.
        let names = await apple.logins(for: "example.test", tab: UUID())
        let found = await apple.password(for: "ada@example.test", host: "example.test", tab: UUID())
        XCTAssertEqual(names, [])
        XCTAssertNil(found)
        XCTAssertEqual(made, 0)
        XCTAssertEqual(fake.handshakes, 0)
        await apple.connect()
        XCTAssertEqual(made, 1)
        XCTAssertEqual(fake.handshakes, 1)
    }

    func testCardPairsAndGoes() async throws {
        let fake = FakeHelper(code: "246810")
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        browser.applePasswords = ApplePasswords(makeLink: { fake })
        let tab = UUID()
        browser.beginApplePairing(on: tab, at: CGRect(x: 10, y: 20, width: 200, height: 30))
        XCTAssertEqual(browser.applePairing?.tab, tab)
        try await settle { browser.applePasswords.state == .code }
        XCTAssertEqual(fake.handshakes, 1)
        // A second Connect while one is under way starts no other handshake.
        browser.beginApplePairing(on: tab, at: .zero)
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(fake.handshakes, 1)
        await browser.applePasswords.enter("246810")
        XCTAssertEqual(browser.applePasswords.state, .paired)
        try await settle { browser.applePairing == nil }
        XCTAssertFalse(fake.stopped)
    }

    func testCancelStopsTheHelper() async throws {
        let fake = FakeHelper(code: "246810")
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        browser.applePasswords = ApplePasswords(makeLink: { fake })
        browser.beginApplePairing(on: UUID(), at: .zero)
        try await settle { browser.applePasswords.state == .code }
        browser.endApplePairing(paired: false)
        XCTAssertNil(browser.applePairing)
        XCTAssertEqual(browser.applePasswords.state, .idle)
        XCTAssertTrue(fake.ended)
        XCTAssertTrue(fake.stopped)
    }

    func testCancelKeepsAPairingAlreadyMade() async throws {
        let fake = FakeHelper(code: "246810")
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        browser.applePasswords = ApplePasswords(makeLink: { fake })
        await browser.applePasswords.connect()
        await browser.applePasswords.enter("246810")
        browser.beginApplePairing(on: UUID(), at: .zero)
        browser.endApplePairing(paired: false)
        XCTAssertEqual(browser.applePasswords.state, .paired)
        XCTAssertFalse(fake.stopped)
    }

    func testStrongPasswordPickFillsBothFieldsAndWaitsForSave() async throws {
        try await checkStrongPassword(.signup)
    }

    func testStrongPasswordChangeLeavesCurrentPasswordAndAsksToUpdate() async throws {
        try await checkStrongPassword(.change)
    }

    func testNamelessChangeRequiresAnAccountChoiceBeforeUpdate() async throws {
        try await checkStrongPassword(.choose)
    }

    func testNamelessChangeUsesTheAppleAccountPickedInThisForm() async throws {
        try await checkStrongPassword(.autofill)
    }

    func testNamelessSignupAsksForAUsernameBeforeSaving() async throws {
        try await checkStrongPassword(.enterNew)
    }

    func testNamelessSignupRechecksTheEnteredUsernameBeforeUpdating() async throws {
        try await checkStrongPassword(.enterExisting)
    }

    // NoWindows prevents activation. Exercise the normal foreground-only lookup.
    private final class FormWindow: NSWindow {
        override var isKeyWindow: Bool { true }
    }

    /// A page that asks for a password alone every few minutes, in a dialog
    /// made anew each time: Apple Passwords' accounts hang from it, a pick
    /// fills it, and the next dialog gets them again. With none kept for the
    /// site, "Open Passwords App" still shows, so a paired Mac showing
    /// nothing at all means the box wasn't taken for a password's.
    func testADialogAskingForThePasswordAgainGetsTheAccountsEachTime() async throws {
        guard #available(macOS 15.4, *) else { return }
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs, saved = (prefs.fillsPasswords, prefs.applePasswords)
        defer { (prefs.fillsPasswords, prefs.applePasswords) = saved; browser.closeAll() }
        prefs.fillsPasswords = true
        prefs.applePasswords = true
        let fake = FakeHelper(code: "246810")
        fake.loginUsers = ["ada@example.test"]
        browser.applePasswords = ApplePasswords(makeLink: { fake })
        await browser.applePasswords.connect()
        await browser.applePasswords.enter(fake.code)
        let tab = browser.newTab(), web = tab.web
        web.frame = CGRect(x: 0, y: 0, width: 800, height: 600)
        let window = FormWindow(contentRect: web.frame, styleMask: .titled, backing: .buffered, defer: false)
        window.contentView = web
        defer { window.contentView = nil }
        web.loadHTMLString("<!doctype html><p>page</p>", baseURL: URL(string: "https://example.test"))
        try await settle { !web.isLoading }
        func ask(_ attributes: String) async throws {
            _ = try await web.callAsyncJavaScript("""
            document.querySelector('[role=dialog]')?.remove();
            const d = document.createElement('div'); d.setAttribute('role', 'dialog'); d.setAttribute('aria-modal', 'true');
            d.innerHTML = '<h2>Open your protected data</h2><label>Your password</label><input type=password id="input-1" \(attributes)><button>Open</button>';
            document.body.append(d); d.querySelector('input').focus();
            """, arguments: [:], in: nil, contentWorld: Web.world)
        }
        for attributes in ["", "autocomplete=off", "autocomplete=one-time-code", "autocomplete=one-time-code"] {
            try await ask(attributes)
            try await settle { browser.suggestionShown?.apple.count == 1 }
            let list = try XCTUnwrap(browser.suggestionShown)
            let index = try XCTUnwrap(list.choices.firstIndex(of: .apple(list.apple[0])))
            for _ in 0...index { XCTAssertTrue(browser.moveChoice(by: 1)) }
            XCTAssertTrue(browser.takeLitChoice())
            var value: Any?
            for _ in 0..<100 where (value as? String ?? "").isEmpty {
                try await Task.sleep(nanoseconds: 10_000_000)
                value = try await web.callAsyncJavaScript("return document.getElementById('input-1').value", arguments: [:], in: nil, contentWorld: Web.world)
            }
            XCTAssertEqual(value as? String, "made-up-secret", attributes)
        }
        fake.status = 3
        try await ask("")
        try await settle { browser.suggestionShown?.choices == [.openApp] }
    }

    private enum PasswordFlow { case signup, change, choose, autofill, enterNew, enterExisting }

    private func checkStrongPassword(_ flow: PasswordFlow) async throws {
        let changing = [.change, .choose, .autofill].contains(flow)
        let nameless = flow != .signup && flow != .change
        let picked = flow == .autofill
        let updating = changing || flow == .enterExisting
        guard #available(macOS 15.4, *) else { return }
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let saved = (prefs.fillsPasswords, prefs.savesPasswords, prefs.applePasswords,
                     prefs.savesToApplePasswords, prefs.generatesPasswords)
        defer {
            (prefs.fillsPasswords, prefs.savesPasswords, prefs.applePasswords,
             prefs.savesToApplePasswords, prefs.generatesPasswords) = saved
            browser.closeAll()
        }
        prefs.fillsPasswords = true
        prefs.savesPasswords = true
        prefs.applePasswords = true
        prefs.savesToApplePasswords = true
        prefs.generatesPasswords = true
        let fake = FakeHelper(code: "246810")
        if nameless {
            fake.loginUsers = ["ada@example.test", "other@example.test"]
        }
        browser.applePasswords = ApplePasswords(makeLink: { fake })
        await browser.applePasswords.connect()
        await browser.applePasswords.enter(fake.code)
        let tab = browser.newTab(), web = tab.web
        web.frame = CGRect(x: 0, y: 0, width: 800, height: 600)
        let window = FormWindow(contentRect: web.frame, styleMask: .titled, backing: .buffered, defer: false)
        if nameless && changing { window.contentView = web }
        defer { window.contentView = nil }
        let user = updating ? "ada@example.test" : "new@example.test"
        let current = changing ? "<input id=old type=password autocomplete=current-password value=original>" : ""
        let name = nameless ? "" : "<input autocomplete=username value='\(user)'>"
        web.loadHTMLString("""
            <!doctype html><form onsubmit="event.preventDefault(); this.remove()">
            \(name)
            \(current)
            <input id=p type=password autocomplete=new-password>
            <input id=c type=password autocomplete=new-password>
            <button>Join</button></form>
            """, baseURL: URL(string: "https://example.test"))
        try await settle { !web.isLoading }
        if nameless { tab.gaveName("other@example.test") }
        if picked {
            _ = try await web.callAsyncJavaScript("document.getElementById('old').focus()", arguments: [:],
                                                  in: nil, contentWorld: Web.world)
            try await settle { browser.suggestionShown?.apple.contains { $0.user == user } == true }
            let list = try XCTUnwrap(browser.suggestionShown)
            let account = try XCTUnwrap(list.apple.first { $0.user == user })
            let index = try XCTUnwrap(list.choices.firstIndex(of: .apple(account)))
            for _ in 0...index { XCTAssertTrue(browser.moveChoice(by: 1)) }
            XCTAssertTrue(browser.takeLitChoice())
            try await settle { tab.appleFill?.user == user }
        }
        _ = try await web.callAsyncJavaScript("document.getElementById('p').focus()", arguments: [:],
                                              in: nil, contentWorld: Web.world)
        try await settle { browser.suggestionShown?.choices == [.generate] }
        XCTAssertFalse(fake.commands.contains(6))
        XCTAssertTrue(browser.moveChoice(by: 1))
        XCTAssertTrue(browser.takeLitChoice())
        let filled = try await web.callAsyncJavaScript("""
            const p = document.getElementById('p'), c = document.getElementById('c');
            const old = document.getElementById('old');
            return !!p.value && p.value === c.value && (!old || old.value === expected);
            """, arguments: ["expected": picked ? "made-up-secret" : "original"], in: nil, contentWorld: Web.world)
        XCTAssertEqual(filled as? Bool, true)
        XCTAssertNil(browser.offering)
        _ = try await web.callAsyncJavaScript("document.querySelector('form').requestSubmit()",
                                               arguments: [:], in: nil, contentWorld: Web.world)
        try await settle { browser.offering != nil }
        XCTAssertNil(fake.saveMessage)
        if flow == .enterNew || flow == .enterExisting {
            let entry = try XCTUnwrap(browser.offering)
            XCTAssertTrue(entry.needsUsername)
            browser.keepOffer(entry)
            browser.identifyAppleAccount("  ", for: entry)
            XCTAssertEqual(browser.offering, entry)
            browser.identifyAppleAccount(" " + user + " ", for: entry)
            try await settle { browser.offering?.login.user == user }
            browser.identifyAppleAccount("other@example.test", for: entry)
            XCTAssertNil(fake.saveMessage)
        } else if flow == .choose {
            let menu = try XCTUnwrap(browser.offering)
            XCTAssertTrue(menu.login.user.isEmpty)
            XCTAssertEqual(menu.accounts, fake.loginUsers)
            browser.keepOffer(menu)
            browser.selectAppleAccount("not-listed", for: menu)
            XCTAssertEqual(browser.offering, menu)
            browser.selectAppleAccount(user, for: menu)
            browser.selectAppleAccount("other@example.test", for: menu)
            browser.keepOffer(menu)
            XCTAssertNil(fake.saveMessage)
        }
        XCTAssertEqual(browser.offering?.login.user, user)
        XCTAssertEqual(browser.offering?.changed, updating)
        XCTAssertNotEqual(browser.offering?.login.password, "original")
        browser.keepOffer()
        try await settle { fake.saveMessage != nil }
        XCTAssertEqual(Array(fake.commands.suffix(3)), [4, 4, 6])
        XCTAssertEqual(fake.commands.filter { $0 == 6 }.count, 1)
        XCTAssertEqual(fake.commands.filter { $0 == 5 }.count, picked ? 1 : 0)
    }

    func testAppleSaveOfferUsesTheSubmittedOriginAndRequiresAChoice() async throws {
        guard #available(macOS 15.4, *) else { return }
        let fake = FakeHelper(code: "246810")
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let saved = (prefs.savesPasswords, prefs.applePasswords, prefs.savesToApplePasswords)
        defer {
            (prefs.savesPasswords, prefs.applePasswords, prefs.savesToApplePasswords) = saved
            browser.closeAll()
        }
        prefs.savesPasswords = true
        prefs.applePasswords = true
        prefs.savesToApplePasswords = false
        browser.applePasswords = ApplePasswords(makeLink: { fake })
        let (tab, _) = try page(in: browser, "https://finished.example.test/")
        let origin = "https://login.example.test:8443"
        func submit(_ user: String, origin: String?) {
            let login = Login(host: "login.example.test", user: user, password: "synthetic-secret",
                              used: nil, clear: origin == nil)
            tab.onCredentials?(tab, login, origin, false, false)
        }
        submit("local-fixture", origin: origin)
        XCTAssertEqual(browser.offering?.destination, .search)
        browser.dropOffer()

        prefs.savesToApplePasswords = true
        submit("cleartext-fixture", origin: nil)
        XCTAssertNil(browser.offering)
        submit("new@example.test", origin: origin)
        try await settle { browser.offering != nil }
        XCTAssertEqual(browser.offering?.destination, .apple(origin: origin, tab: tab.id))
        XCTAssertTrue(fake.commands.isEmpty, "An offer alone never starts pairing or writes")
        await browser.applePasswords.connect()
        await browser.applePasswords.enter(fake.code)
        XCTAssertTrue(fake.commands.isEmpty, "Pairing alone never writes")
        browser.keepOffer()
        try await settle { browser.announcement == "Saved to Apple Passwords" }
        XCTAssertEqual(fake.commands, [4, 6])
        XCTAssertEqual(fake.asked.last?["NURL"] as? String, origin)

        submit("ada@example.test", origin: origin)
        try await settle { fake.commands == [4, 6, 4] }
        XCTAssertNil(browser.offering, "An account kept by Apple has no new-account offer")
    }

    func testExistingAppleLoginAsksForAnUpdateEvenOnAnOrdinarySignIn() async throws {
        guard #available(macOS 15.4, *) else { return }
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let saved = (prefs.savesPasswords, prefs.applePasswords, prefs.savesToApplePasswords)
        defer {
            (prefs.savesPasswords, prefs.applePasswords, prefs.savesToApplePasswords) = saved
            browser.closeAll()
        }
        prefs.savesPasswords = true
        prefs.applePasswords = true
        prefs.savesToApplePasswords = true
        let fake = FakeHelper(code: "246810")
        browser.applePasswords = ApplePasswords(makeLink: { fake })
        let (tab, _) = try page(in: browser, "https://example.test/")
        let login = Login(host: "example.test", user: "ada@example.test", password: "new-fixture", used: nil, clear: false)
        let origin = "https://example.test"
        tab.onCredentials?(tab, login, origin, false, false)
        try await settle { browser.offering != nil }
        let initial = try XCTUnwrap(browser.offering)
        XCTAssertFalse(initial.changed)
        await browser.applePasswords.connect()
        await browser.applePasswords.enter(fake.code)
        browser.keepOffer(initial)
        try await settle { browser.offering?.changed == true }
        browser.keepOffer(initial)
        XCTAssertNil(fake.saveMessage)
        browser.dropOffer()

        tab.appleFill = AppleFill(host: login.host, user: login.user, password: login.password)
        tab.onCredentials?(tab, login, origin, false, false)
        XCTAssertNil(browser.offering)
        tab.appleFill = nil
        tab.onCredentials?(tab, login, origin, false, false)
        try await settle { browser.offering?.changed == true }
        XCTAssertNil(fake.saveMessage)
        browser.keepOffer()
        try await settle { browser.announcement == "Updated in Apple Passwords" }
        XCTAssertEqual(fake.commands.filter { $0 == 6 }.count, 1)
    }

    func testWebKitPasswordChangeWaitsForConfirmation() async throws {
        guard #available(macOS 15.4, *) else { return }
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let saved = (prefs.savesPasswords, prefs.applePasswords, prefs.savesToApplePasswords)
        defer {
            (prefs.savesPasswords, prefs.applePasswords, prefs.savesToApplePasswords) = saved
            browser.closeAll()
        }
        prefs.savesPasswords = true
        prefs.applePasswords = true
        prefs.savesToApplePasswords = true
        let fake = FakeHelper(code: "246810")
        browser.applePasswords = ApplePasswords(makeLink: { fake })
        await browser.applePasswords.connect()
        await browser.applePasswords.enter(fake.code)
        let tab = browser.newTab(), web = tab.web
        web.frame = CGRect(x: 0, y: 0, width: 800, height: 600)
        web.loadHTMLString("""
            <!doctype html><form onsubmit="event.preventDefault(); this.remove()">
            <input autocomplete=username value="ada@example.test">
            <input type=password autocomplete=current-password>
            <input type=password autocomplete=new-password>
            <input type=password autocomplete=new-password>
            <button>Change password</button></form>
            """, baseURL: URL(string: "https://example.test"))
        try await settle { !web.isLoading }
        _ = try await web.callAsyncJavaScript("""
            const fields = document.querySelectorAll('input[type=password]');
            fields.forEach((field, index) => {
              field.value = index ? 'synthetic-new' : 'synthetic-old';
              field.dispatchEvent(new Event('input', { bubbles: true }));
            });
            fields[0].form.requestSubmit();
            """, arguments: [:], in: nil, contentWorld: Web.world)
        try await settle { browser.offering != nil }
        let offer = try XCTUnwrap(browser.offering)
        XCTAssertTrue(offer.changed)
        XCTAssertEqual(offer.login.password, "synthetic-new")
        XCTAssertEqual(offer.destination, .apple(origin: "https://example.test", tab: tab.id))
        XCTAssertNil(fake.saveMessage)
        browser.dropOffer()
        browser.keepOffer(offer)
        XCTAssertNil(fake.saveMessage)
    }

    func testWebKitSignInAndSignUpOfferNewAccountsToApple() async throws {
        guard #available(macOS 15.4, *) else { return }
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let saved = (prefs.savesPasswords, prefs.applePasswords, prefs.savesToApplePasswords)
        defer {
            (prefs.savesPasswords, prefs.applePasswords, prefs.savesToApplePasswords) = saved
            browser.closeAll()
        }
        prefs.savesPasswords = true
        prefs.applePasswords = true
        prefs.savesToApplePasswords = true
        let fake = FakeHelper(code: "246810")
        browser.applePasswords = ApplePasswords(makeLink: { fake })
        await browser.applePasswords.connect()
        await browser.applePasswords.enter(fake.code)
        let origin = "https://login.example.test"
        for field in ["current-password", "new-password"] {
            let tab = browser.newTab(), web = tab.web
            web.frame = CGRect(x: 0, y: 0, width: 800, height: 600)
            web.loadHTMLString("""
                <!doctype html><form>
                <input id="user" autocomplete="username">
                <input id="pw" type="password" autocomplete="\(field)">
                <button>Continue</button></form>
                <script>document.querySelector('form').addEventListener('submit', event => {
                  event.preventDefault(); event.target.remove();
                });</script>
                """, baseURL: try XCTUnwrap(URL(string: origin)))
            let script = """
                const pass = document.getElementById('pw');
                if (!pass || !window.__officeForms) return false;
                document.getElementById('user').value = user;
                pass.value = 'synthetic-secret';
                pass.dispatchEvent(new Event('input', { bubbles: true }));
                pass.form.requestSubmit();
                return true;
                """
            var submitted = false
            for _ in 0..<100 where !submitted {
                submitted = (try? await web.callAsyncJavaScript(script, arguments: ["user": field],
                                                               in: nil, contentWorld: Web.world)) as? Bool == true
                if !submitted { try await Task.sleep(for: .milliseconds(20)) }
            }
            XCTAssertTrue(submitted)
            try await settle { browser.offering?.login.user == field }
            XCTAssertEqual(browser.offering?.destination, .apple(origin: origin, tab: tab.id))
            browser.keepOffer()
            try await settle { fake.asked.last?["NUSR"] as? String == field }
        }
        XCTAssertEqual(fake.commands, [4, 4, 6, 4, 4, 6])
    }

    /// The whole way, with no page: the caret in a box for a code, the
    /// accounts under it, a pick, the code asked for.
    func testACodeBoxHangsItsAccountsAndAPickAsksForTheCode() async throws {
        let fake = FakeHelper(code: "246810")
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll(); browser.prefs.applePasswords = false }
        browser.applePasswords = ApplePasswords(makeLink: { fake })
        let (tab, spot) = try page(in: browser, "https://sso.example.test/otp")

        // Off: nothing asked, nothing up.
        browser.prefs.applePasswords = false
        tab.onField?(tab, spot, false, false, true, true, nil)
        XCTAssertNil(browser.suggesting)
        XCTAssertEqual(fake.handshakes, 0)

        // On, not paired: a row to connect, and the helper not yet run.
        browser.prefs.applePasswords = true
        tab.onField?(tab, spot, false, false, true, false, nil)
        tab.onField?(tab, spot, false, false, true, true, nil)
        XCTAssertEqual(browser.suggesting?.appleConnect, true)
        XCTAssertEqual(browser.suggesting?.appleOffer, nil)
        XCTAssertEqual(fake.handshakes, 0)

        // Paired: the accounts, without their codes.
        await browser.applePasswords.connect()
        await browser.applePasswords.enter("246810")
        tab.onField?(tab, nil, false, false, false, false, nil)
        XCTAssertNil(browser.suggesting?.codes.first)
        tab.onField?(tab, spot, false, false, true, true, nil)
        try await settle { browser.suggesting?.codes.isEmpty == false }
        let list = try XCTUnwrap(browser.suggesting)
        XCTAssertEqual(list.codes.map(\.user), ["ada@example.test"])
        XCTAssertEqual(list.logins, [])
        XCTAssertTrue(list.wide, "a box that says so: the site's other hosts' codes come too")
        XCTAssertEqual(list.spot, spot)
        XCTAssertEqual(fake.commands, [16])

        // A click on its way as the list came up is not a choice.
        browser.choose(list.codes[0])
        XCTAssertEqual(fake.commands, [16])
        XCTAssertNotNil(browser.suggesting)
        try await Task.sleep(nanoseconds: 550_000_000)
        browser.choose(list.codes[0])
        XCTAssertNil(browser.suggesting)
        try await settle { fake.commands == [16, 17] }

        // Picked: the list stays down until the caret leaves the box.
        tab.onField?(tab, spot, false, false, true, true, nil)
        XCTAssertNil(browser.suggesting)
    }

    /// A box only guessed to take a code: no row of its own, and only codes
    /// kept for this very host. The helper's account here is example.test's.
    func testAGuessedCodeBoxGetsThisHostsCodesAloneAndNoConnectRow() async throws {
        let fake = FakeHelper(code: "246810")
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll(); browser.prefs.applePasswords = false }
        browser.applePasswords = ApplePasswords(makeLink: { fake })
        browser.prefs.applePasswords = true
        let (sub, spot) = try page(in: browser, "https://sso.example.test/otp")

        // Not paired: nothing up, and the helper not run.
        sub.onField?(sub, spot, false, false, false, true, nil)
        XCTAssertNil(browser.suggesting)
        XCTAssertEqual(fake.handshakes, 0)

        await browser.applePasswords.connect()
        await browser.applePasswords.enter("246810")

        // Another host of the site: asked, and not offered.
        sub.onField?(sub, nil, false, false, false, false, nil)
        sub.onField?(sub, spot, false, false, false, true, nil)
        try await settle { fake.commands == [16] }
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertNil(browser.suggesting)

        // This very host: offered, and a pick asks for the code.
        let (own, _) = try page(in: browser, "https://example.test/otp")
        own.onField?(own, spot, false, false, false, true, nil)
        try await settle { browser.suggesting?.codes.isEmpty == false }
        let list = try XCTUnwrap(browser.suggesting)
        XCTAssertFalse(list.wide)
        try await Task.sleep(nanoseconds: 550_000_000)
        browser.choose(list.codes[0])
        try await settle { fake.commands == [16, 16, 17] }
    }

    func testAnotherSitesCodeIsNotOfferedAndNotInAPrivateTabOrPlainHttp() async throws {
        let fake = FakeHelper(code: "246810")
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll(); browser.prefs.applePasswords = false }
        browser.applePasswords = ApplePasswords(makeLink: { fake })
        browser.prefs.applePasswords = true
        await browser.applePasswords.connect()
        await browser.applePasswords.enter("246810")

        // The helper's account is example.test's; this page is someone else's.
        let (other, spot) = try page(in: browser, "https://example.net/otp")
        other.onField?(other, spot, false, false, true, true, nil)
        try await settle { fake.commands == [16] }
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertNil(browser.suggesting)

        let (clear, _) = try page(in: browser, "http://sso.example.test/otp")
        clear.onField?(clear, spot, false, false, true, true, nil)
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertNil(browser.suggesting)
        XCTAssertEqual(fake.commands, [16], "plain http isn't even asked about")
    }

    private func page(in browser: Browser, _ address: String) throws -> (Tab, CGRect) {
        let url = try XCTUnwrap(URL(string: address))
        browser.newTab()
        let tab = try XCTUnwrap(browser.tabs.last)
        tab.restore(url: url, title: "Code")
        browser.activeID = tab.id
        return (tab, CGRect(x: 40, y: 120, width: 280, height: 30))
    }

    private func settle(_ done: @MainActor () -> Bool) async throws {
        for _ in 0..<200 where !done() { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertTrue(done())
    }
}

/// S = (A·vᵘ)ᵇ.
private final class FakeHelper: AppleLink {
    var onMessage: (([String: Any]) -> Void)?
    var onEnd: (() -> Void)?
    let code: String
    var sessionVersion = 1
    var lieAboutProof = false
    var fillsCodes = true
    /// The commands asked about a site, in order.
    private(set) var commands: [Int] = []
    private(set) var handshakes = 0
    private(set) var verifications = 0
    private(set) var asked: [[String: Any]] = []
    /// `silent` as Apple's helper answers every add or change: status 0,
    /// under the command for names, with no list; the account there or not.
    enum SaveReply { case sealed(Int), accounts, bare, malformed, silent(kept: Bool) }
    /// What the question about names is answered with after a silent save.
    var namesAfterSave: [String: Any]?
    /// The helper goes instead of answering that question.
    var goneAfterSave = false
    var loginUsers = ["ada@example.test"]
    var saveReply: SaveReply = .sealed(0)
    private(set) var saveMessage: [String: Any]?
    private(set) var ended = false
    private(set) var stopped = false
    /// The tab events sent, as they were.
    private(set) var tabEvents: [[String: Any]] = []
    /// "Open Passwords App" as sent, unsealed.
    private(set) var opened: [[String: Any]] = []
    /// Answers every question with this status instead, if set.
    var status: Int?
    /// Hears questions about a site and never answers them, as a helper
    /// slow to come back after the Mac wakes.
    var mute = false
    private var tid = ""
    private var a = SRPNumber(1), b = SRPNumber(1), v = SRPNumber(1)
    private var salt: [UInt8] = []
    private var key: SymmetricKey?

    init(code: String) { self.code = code }

    func start() throws {}
    func stop() { stopped = true }

    private static func hash(_ parts: [UInt8]...) -> [UInt8] {
        var hasher = SHA256()
        parts.forEach { hasher.update(data: $0) }
        return Array(hasher.finalize())
    }

    private func json(_ text: Any?) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data((text as? String ?? "").utf8))) as? [String: Any] ?? [:]
    }

    private func b64(_ object: [String: Any]) -> String {
        try! JSONSerialization.data(withJSONObject: object).base64EncodedString()
    }

    private func answer(_ reply: [String: Any]) {
        DispatchQueue.main.async { self.onMessage?(reply) }
    }

    func send(_ message: [String: Any]) throws {
        let mod = SRPClient.modulus, n = SRPClient.group, g = SRPClient.generator
        switch message["cmd"] as? Int {
        case 14:
            answer(["cmd": 14, "capabilities": ["shouldUseBase64": false, "secretSessionVersion": sessionVersion, "canFillOneTimeCodes": fillsCodes]])
        case 0:
            ended = true
        case 8:
            tabEvents.append(message)
        case 13:
            opened.append(message)
        case 2:
            let msg = json(message["msg"])
            let pake = (try? JSONSerialization.jsonObject(with: Data(base64Encoded: msg["PAKE"] as! String)!)) as! [String: Any]
            if msg["QID"] as? String == "m0" {
                handshakes += 1
                tid = pake["TID"] as! String
                a = SRPNumber(hex: pake["A"] as! String)!
                salt = SRPClient.secureRandom(16)
                b = SRPNumber(bytes: SRPClient.secureRandom(32))
                let x = SRPNumber(bytes: Self.hash(salt, Self.hash(Array("\(tid):\(code)".utf8))))
                v = mod.power(g, x)
                let k = SRPNumber(bytes: Self.hash(n.bytes, g.padded(384)))
                var bigB = mod.multiply(k, v) + mod.power(g, b)
                if !(bigB < n) { bigB = bigB - n }
                answer(["cmd": 2, "payload": ["QID": "m0", "PAKE": b64(["TID": tid, "MSG": 1, "B": "0x" + Data(bigB.bytes).hexString,
                                                                    "s": "0x" + Data(salt).hexString, "PROTO": 1, "VER": "1.0"])]])
            } else {
                verifications += 1
                let k = SRPNumber(bytes: Self.hash(n.bytes, g.padded(384)))
                let bigB = SRPNumber(bytes: {
                    var x = mod.multiply(k, v) + mod.power(g, b)
                    if !(x < n) { x = x - n }
                    return x.bytes
                }())
                let u = SRPNumber(bytes: Self.hash(a.padded(384), bigB.padded(384)))
                let s = mod.power(mod.multiply(a, mod.power(v, u)), b)
                let sessionKey = Self.hash(s.bytes)
                let hn = Self.hash(n.bytes), hg = Self.hash(g.padded(384))
                let m = Self.hash(zip(hn, hg).map { $0 ^ $1 }, Self.hash(Array(tid.utf8)), salt, a.bytes, bigB.bytes, sessionKey)
                let theirs = [UInt8](Data(hexString: pake["M"] as! String)!)
                guard theirs == m else {
                    answer(["cmd": 2, "payload": ["QID": "m2", "PAKE": b64(["TID": tid, "MSG": 3, "ErrCode": 1])]])
                    return
                }
                key = SymmetricKey(data: sessionKey.prefix(16))
                var hamk = Self.hash(a.bytes, m, sessionKey)
                if lieAboutProof { hamk[0] ^= 1 }
                answer(["cmd": 2, "payload": ["QID": "m2", "PAKE": b64(["TID": tid, "MSG": 3, "ErrCode": 0,
                                                                    "HAMK": Data(hamk).hexString])]])
            }
        case let command? where [4, 5, 6, 16, 17].contains(command):
            guard let key else { return }
            commands.append(command)
            if mute { return }
            if command == 4, saveMessage != nil, goneAfterSave { DispatchQueue.main.async { self.onEnd?() }; return }
            let payload = json(message["payload"])
            let smsg = json(payload["SMSG"])
            let sealed = [UInt8](Data(hexString: smsg["SDATA"] as! String)!)
            let iv = Array(sealed.suffix(16)), body = sealed.dropLast(16)
            let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: iv), ciphertext: body.dropLast(16), tag: body.suffix(16))
            let question = json(String(decoding: try AES.GCM.open(box, using: key), as: UTF8.self))
            asked.append(question)
            var reply: [String: Any] = ["STATUS": 3]
            var replyCommand = command
            let account: [String: Any] = ["username": "ada@example.test", "domain": "example.test", "source": "totp"]
            if command == 16, question["ACT"] as? Int == 5, question["TYPE"] as? String == "oneTimeCodes" {
                reply = ["STATUS": 0, "Entries": [account]]
            } else if command == 17, question["ACT"] as? Int == 2, question["TYPE"] as? String == "oneTimeCodes" {
                reply = ["STATUS": 0, "Entries": [account.merging(["code": "135790"]) { $1 }]]
            } else if command == 4 {
                reply = ["STATUS": 0, "Entries": loginUsers.map { ["USR": $0, "sites": ["example.test"]] as [String: Any] }]
                if saveMessage != nil, let namesAfterSave { reply = namesAfterSave }
            } else if command == 6 {
                saveMessage = message
                switch saveReply {
                case .sealed(let status): reply = ["STATUS": status]
                case .accounts:
                    replyCommand = 4
                    let user = question["NUSR"] as? String ?? "", url = question["NURL"] as? String ?? ""
                    reply = ["STATUS": 0, "Entries": [["USR": user, "sites": [url]]]]
                case .silent(let kept):
                    replyCommand = 4
                    if kept { loginUsers.append(question["NUSR"] as? String ?? "") }
                    reply = ["STATUS": 0, "RequiresUserAuthenticationToFill": true]
                case .bare:
                    answer(["cmd": 6])
                    return
                case .malformed:
                    answer(["cmd": 6, "payload": ["SMSG": [:]]])
                    return
                }
            } else if question["USR"] as? String == "ada@example.test" {
                reply = ["STATUS": 0, "Entries": [["USR": "ada@example.test", "PWD": "made-up-secret", "sites": ["example.test"]]]]
            }
            if let status { reply = ["STATUS": status] }
            let replyIV = SRPClient.secureRandom(16)
            let out = try AES.GCM.seal(try JSONSerialization.data(withJSONObject: reply), using: key, nonce: AES.GCM.Nonce(data: replyIV))
            let framed = replyIV + [UInt8](out.ciphertext) + [UInt8](out.tag)
            answer(["cmd": replyCommand, "tabId": message["tabId"] ?? 0,
                    "payload": ["QID": payload["QID"] ?? "", "SMSG": ["TID": tid, "SDATA": Data(framed).hexString]]])
        default:
            break
        }
    }
}

/// A made-up helper in node, independent of Search's arithmetic: BigInt
/// and node's own crypto. It pairs with the code 314159, speaks Chrome's
/// framing on stdin and stdout, and answers in hex or base64 as
/// APW_FAKE_BASE64 says.
private enum NodeHelper {
    static let source = #"""
    const crypto = require("node:crypto");
    const B64 = process.env.APW_FAKE_BASE64 === "1";
    const N = BigInt("0xFFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B139B22514A08798E3404DDEF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7EDEE386BFB5A899FA5AE9F24117C4B1FE649286651ECE45B3DC2007CB8A163BF0598DA48361C55D39A69163FA8FD24CF5F83655D23DCA3AD961C62F356208552BB9ED529077096966D670C354E4ABC9804F1746C08CA18217C32905E462E36CE3BE39E772C180E86039B2783A2EC07A28FB5C55DF06F4C52C9DE2BCBF6955817183995497CEA956AE515D2261898FA051015728E5A8AAAC42DAD33170D04507A33A85521ABDF1CBA64ECFB850458DBEF0A8AEA71575D060C7DB3970F85A6E1E4C7ABF5AE8CDB0933D71E8C94E04A25619DCEE3D2261AD2EE6BF12FFA06D98A0864D87602733EC86A64521F2B18177B200CBBE117577A615D6C770988C0BAD946E208E24FA074E5AB3143DB5BFCE0FD108E4B82D120A93AD2CAFFFFFFFFFFFFFFFF");
    const g = 5n, CODE = "314159";
    const hex = (b) => Buffer.from(b).toString("hex");
    const big = (b) => BigInt("0x" + (hex(b) || "0"));
    const bytes = (n) => { let h = n.toString(16); if (h.length % 2) h = "0" + h; return Buffer.from(h, "hex"); };
    const pad = (b) => Buffer.concat([Buffer.alloc(384 - b.length), b]);
    const H = (...p) => crypto.createHash("sha256").update(Buffer.concat(p.map((x) => typeof x === "string" ? Buffer.from(x) : x))).digest();
    const pow = (b, e, m) => { let r = 1n; b %= m; while (e > 0n) { if (e & 1n) r = r * b % m; b = b * b % m; e >>= 1n; } return r; };
    const ser = (b, prefix = true) => B64 ? Buffer.from(b).toString("base64") : (prefix ? "0x" : "") + hex(b);
    const de = (s) => B64 ? Buffer.from(s, "base64") : Buffer.from(s.replace(/^0x/, ""), "hex");
    let st = {};
    function send(o) { const d = Buffer.from(JSON.stringify(o)); const h = Buffer.alloc(4); h.writeUInt32LE(d.length); process.stdout.write(Buffer.concat([h, d])); }
    function handle(m) {
      if (m.cmd === 14) return send({ cmd: 14, capabilities: { shouldUseBase64: B64, secretSessionVersion: 1, canFillOneTimeCodes: true } });
      if (m.cmd === 0) return process.exit(0);
      if (m.cmd === 2) {
        const msg = JSON.parse(m.msg), p = JSON.parse(Buffer.from(msg.PAKE, "base64").toString());
        if (msg.QID === "m0") {
          if (msg.HSTBRSR !== "Chrome" || JSON.stringify(p.PROTO) !== "[1]") return send({ cmd: 2, payload: { QID: "m0", PAKE: Buffer.from(JSON.stringify({ TID: p.TID, ErrCode: 9 })).toString("base64") } });
          st = { TID: p.TID, A: big(de(p.A)), salt: crypto.randomBytes(16), b: big(crypto.randomBytes(32)) };
          const x = big(H(st.salt, H(st.TID + ":" + CODE)));
          st.v = pow(g, x, N);
          const k = big(H(bytes(N), pad(bytes(g))));
          st.B = (k * st.v + pow(g, st.b, N)) % N;
          return send({ cmd: 2, payload: { QID: "m0", PAKE: Buffer.from(JSON.stringify({ TID: st.TID, MSG: 1, B: ser(bytes(st.B)), s: ser(st.salt), PROTO: 1, VER: "1.0" })).toString("base64") } });
        }
        const u = big(H(pad(bytes(st.A)), pad(bytes(st.B))));
        const S = pow(st.A * pow(st.v, u, N) % N, st.b, N), K = H(bytes(S));
        const hNg = Buffer.from(H(bytes(N)).map((c, i) => c ^ H(pad(bytes(g)))[i]));
        const M = H(hNg, H(st.TID), st.salt, bytes(st.A), bytes(st.B), K);
        if (hex(de(p.M)) !== hex(M)) return send({ cmd: 2, payload: { QID: "m2", PAKE: Buffer.from(JSON.stringify({ TID: st.TID, MSG: 3, ErrCode: 1 })).toString("base64") } });
        st.key = K.subarray(0, 16);
        return send({ cmd: 2, payload: { QID: "m2", PAKE: Buffer.from(JSON.stringify({ TID: st.TID, MSG: 3, ErrCode: 0, HAMK: ser(H(bytes(st.A), M, K), false) })).toString("base64") } });
      }
      if ([4, 5, 16, 17].includes(m.cmd)) {
        const payload = JSON.parse(m.payload), smsg = JSON.parse(payload.SMSG), sealed = de(smsg.SDATA);
        const iv = sealed.subarray(sealed.length - 16), body = sealed.subarray(0, sealed.length - 16);
        const d = crypto.createDecipheriv("aes-128-gcm", st.key, iv); d.setAuthTag(body.subarray(body.length - 16));
        const q = JSON.parse(Buffer.concat([d.update(body.subarray(0, body.length - 16)), d.final()]).toString());
        let r = { STATUS: 3 };
        if (m.cmd === 4 && q.ACT === 5 && q.URL === "www.example.test") r = { STATUS: 0, Entry_0: { USR: "ada@example.test", sites: ["example.test"] }, Entry_1: { USR: "bob@example.test", sites: ["www.example.test"] } };
        if (m.cmd === 5 && q.ACT === 2 && q.USR === "bob@example.test") r = { STATUS: 0, Entries: [{ USR: "bob@example.test", PWD: "another-made-up-one", sites: ["www.example.test"] }] };
        const codes = { username: "ada@example.test", domain: "example.test", source: "totp" };
        if (m.cmd === 16 && q.ACT === 5 && q.TYPE === "oneTimeCodes" && q.frameURLs[0] === "https://www.example.test/") r = { STATUS: 0, Entry_0: codes };
        if (m.cmd === 17 && q.ACT === 2 && q.TYPE === "oneTimeCodes") r = { STATUS: 0, Entries: [{ ...codes, code: "135790" }] };
        const riv = crypto.randomBytes(16), c = crypto.createCipheriv("aes-128-gcm", st.key, riv);
        const ct = Buffer.concat([c.update(JSON.stringify(r)), c.final(), c.getAuthTag()]);
        return send({ cmd: m.cmd, tabId: m.tabId, payload: { QID: payload.QID, SMSG: JSON.stringify({ TID: st.TID, SDATA: ser(Buffer.concat([riv, ct]), false) }) } });
      }
    }
    let buf = Buffer.alloc(0);
    process.stdin.on("data", (c) => { buf = Buffer.concat([buf, c]); while (buf.length >= 4) { const n = buf.readUInt32LE(0); if (buf.length < 4 + n) break; const m = JSON.parse(buf.subarray(4, 4 + n)); buf = buf.subarray(4 + n); handle(m); } });
    process.stdin.on("end", () => process.exit(0));
    """#
}
