// ML-DSA-65 for Search's update feed (idea 1722), on top of its Developer ID
// signature, never instead of it. Needs macOS 26 (CryptoKit's ML-DSA).
//
//   swift scripts/mldsa.swift keygen <private key file>
//       once: writes a new private key to that file (never the repo, never
//       overwritten) and prints the public key for Updater.postQuantumKey
//   swift scripts/mldsa.swift sign <appcast.json> <signature out> <public key>
//       the private key on stdin (build.sh pipes it in); refuses a key that
//       isn't the one whose public half is given, and checks what it signed
//   swift scripts/mldsa.swift verify <appcast.json> <signature> <public key>
//       exit 0 only for a signature that holds up (publish.sh)
import CryptoKit
import Foundation

let context = Data("com.officecommun.search.appcast".utf8) // = Updater.postQuantumContext

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("mldsa: \(message)\n".utf8))
    exit(1)
}

guard #available(macOS 26, *) else {
    fail("ML-DSA needs macOS 26")
}

func publicKey(_ base64: String) -> MLDSA65.PublicKey {
    guard let raw = Data(base64Encoded: base64), let key = try? MLDSA65.PublicKey(rawRepresentation: raw)
    else {
        fail("that public key doesn't read as ML-DSA-65 (base64 of its raw representation)")
    }
    return key
}

func read(_ path: String) -> Data {
    guard let data = FileManager.default.contents(atPath: path) else {
        fail("can't read \(path)")
    }
    return data
}

let args = CommandLine.arguments.dropFirst()
switch (args.first, args.count) {
case ("keygen", 2):
    let path = args[args.startIndex + 1]
    // O_EXCL: never over a file (or a link) already there; 0600 from the
    // first byte, not set after the key is written.
    let fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
    guard fd >= 0 else {
        fail(errno == EEXIST ? "\(path) is already there — not overwriting a key" : "can't write \(path)")
    }
    let key = try MLDSA65.PrivateKey()
    let text = Data((key.integrityCheckedRepresentation.base64EncodedString() + "\n").utf8)
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    do {
        try handle.write(contentsOf: text)
        try handle.synchronize()
        try handle.close()
    } catch {
        unlink(path)
        fail("can't write \(path)")
    }
    print(key.publicKey.rawRepresentation.base64EncodedString())
case ("sign", 4):
    let feed = read(args[args.startIndex + 1])
    let expected = publicKey(args[args.startIndex + 3])
    let text = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    guard let raw = Data(base64Encoded: text), let key = try? MLDSA65.PrivateKey(integrityCheckedRepresentation: raw)
    else {
        fail("no private key on stdin, or not one scripts/mldsa-keygen wrote")
    }
    guard key.publicKey.rawRepresentation == expected.rawRepresentation
    else {
        fail("this private key isn't the one for Updater.postQuantumKey — not signing")
    }
    let signature = try key.signature(for: feed, context: context)
    guard expected.isValidSignature(signature, for: feed, context: context)
    else {
        fail("the signature doesn't check out")
    }
    guard FileManager.default.createFile(atPath: args[args.startIndex + 2], contents: signature)
    else {
        fail("can't write \(args[args.startIndex + 2])")
    }
case ("verify", 4):
    let feed = read(args[args.startIndex + 1])
    let signature = read(args[args.startIndex + 2])
    guard publicKey(args[args.startIndex + 3]).isValidSignature(signature, for: feed, context: context)
    else {
        fail("\(args[args.startIndex + 1]): the ML-DSA-65 signature doesn't hold up")
    }
default:
    fail(
        "usage: mldsa.swift keygen <file> | sign <feed> <signature> <public key> | verify <feed> <signature> <public key>"
    )
}
