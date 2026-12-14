import Foundation
#if canImport(ICU)
import ICU
#endif

/// Decode a domain for display only after IDNA validation and spoof checks.
enum InternationalDomain {
    static func isInternational(_ name: String) -> Bool {
        !name.allSatisfy(\.isASCII) || name.lowercased().split(separator: ".").contains { $0.hasPrefix("xn--") }
    }

    #if canImport(ICU)
    private static let converter: OpaquePointer? = {
        var status = U_ZERO_ERROR
        let options = UIDNA_USE_STD3_RULES | UIDNA_CHECK_BIDI | UIDNA_CHECK_CONTEXTJ | UIDNA_CHECK_CONTEXTO
            | UIDNA_NONTRANSITIONAL_TO_ASCII | UIDNA_NONTRANSITIONAL_TO_UNICODE
        let converter = uidna_openUTS46(UInt32(options), &status)
        return status.rawValue <= 0 ? converter : nil
    }()

    static var available: Bool { converter != nil }

    static var canCheckDisplay: Bool { available && SpoofAPI.system != nil }

    static func ascii(_ name: String) -> String? { convert(name, toASCII: true) }

    static func displayed(_ host: String) -> String? {
        let ascii = host.lowercased()
        guard ascii.split(separator: ".").contains(where: { $0.hasPrefix("xn--") }),
              let api = SpoofAPI.system,
              let unicode = convert(ascii, toASCII: false),
              unicode != ascii, convert(unicode, toASCII: true) == ascii
        else { return nil }
        let labels = unicode.split(separator: ".").filter { !$0.allSatisfy(\.isASCII) }
        guard !labels.isEmpty, labels.allSatisfy({ safe(String($0), using: api) }) else { return nil }
        return unicode
    }

    private static func convert(_ name: String, toASCII: Bool) -> String? {
        guard let converter, name.utf8.count < 1024 else { return nil }
        var status = U_ZERO_ERROR
        var info = UIDNAInfo()
        info.size = Int16(MemoryLayout<UIDNAInfo>.size)
        var buffer = [CChar](repeating: 0, count: 1024)
        let length = name.withCString { source in
            buffer.withUnsafeMutableBufferPointer { output in
                let convert = toASCII ? uidna_nameToASCII_UTF8 : uidna_nameToUnicodeUTF8
                return convert(converter, source, Int32(name.utf8.count), output.baseAddress, Int32(output.count), &info, &status)
            }
        }
        guard status.rawValue <= 0, info.errors == 0, length > 0, length < buffer.count else { return nil }
        return decode(buffer, count: length)
    }

    private static func decode(_ buffer: [CChar], count: Int32) -> String {
        String(decoding: buffer.prefix(Int(count)).lazy.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    // macOS ships ICU's spoof checker but omits uspoof.h from its SDK. Look
    // up the stable ICU C entry points, keeping a fallback if they are absent.
    private struct SpoofAPI {
        typealias Open = @convention(c) (UnsafeMutablePointer<UErrorCode>) -> OpaquePointer?
        typealias Check = @convention(c) (OpaquePointer, UnsafePointer<CChar>, Int32, UnsafeMutablePointer<Int32>?, UnsafeMutablePointer<UErrorCode>) -> Int32
        typealias Skeleton = @convention(c) (OpaquePointer, UInt32, UnsafePointer<CChar>, Int32, UnsafeMutablePointer<CChar>?, Int32, UnsafeMutablePointer<UErrorCode>) -> Int32

        let checker: OpaquePointer
        let check: Check
        let skeleton: Skeleton

        static let system: SpoofAPI? = {
            guard let library = dlopen("/usr/lib/libicucore.A.dylib", RTLD_LAZY | RTLD_LOCAL) else { return nil }
            guard let open = dlsym(library, "uspoof_open"),
                  let check = dlsym(library, "uspoof_checkUTF8"),
                  let skeleton = dlsym(library, "uspoof_getSkeletonUTF8") else {
                dlclose(library)
                return nil
            }
            var status = U_ZERO_ERROR
            guard let checker = unsafeBitCast(open, to: Open.self)(&status), status.rawValue <= 0 else {
                dlclose(library)
                return nil
            }
            // The checker and the library stay available while Search runs.
            return SpoofAPI(checker: checker, check: unsafeBitCast(check, to: Check.self),
                            skeleton: unsafeBitCast(skeleton, to: Skeleton.self))
        }()
    }

    private static let lookalikeLetters: Set<UInt32> = [0xF0, 0xFE, 0x131, 0x138, 0x13F, 0x140, 0x149, 0x17F]
    private static let strokes: Set<UInt32> = [0x1175, 0x30FC, 0x30CE, 0x4E00, 0x4E28, 0x4E36, 0x30FD, 0x30FE]

    private static func safe(_ label: String, using api: SpoofAPI) -> Bool {
        let scalars = label.unicodeScalars
        if scalars.contains(where: { lookalikeLetters.contains($0.value) }) { return false }
        // The script checks permit Japanese with Latin. Keep Search's
        // existing restriction on strokes that can read as Latin punctuation.
        if scalars.contains(where: { (0x61...0x7A).contains($0.value) }),
           scalars.contains(where: { strokes.contains($0.value) }) { return false }
        var status = U_ZERO_ERROR
        let inputLength = Int32(label.utf8.count)
        return label.withCString { source in
            // A fresh ICU checker uses the Highly Restrictive profile and
            // checks for invisible characters and mixed numbering systems.
            guard api.check(api.checker, source, inputLength, nil, &status) == 0, status.rawValue <= 0 else { return false }
            var buffer = [CChar](repeating: 0, count: 1024)
            let length = buffer.withUnsafeMutableBufferPointer { output in
                api.skeleton(api.checker, 0, source, inputLength, output.baseAddress, Int32(output.count), &status)
            }
            guard status.rawValue <= 0, length > 0, length < buffer.count else { return false }
            // A dot under an otherwise ASCII look-alike can disappear at
            // address-bar sizes. Other diacritics remain in the comparison.
            let skeleton = decode(buffer, count: length).replacingOccurrences(of: "\u{0323}", with: "")
            return !skeleton.allSatisfy(\.isASCII)
        }
    }
    #else
    static let available = false
    static let canCheckDisplay = false
    static func ascii(_ name: String) -> String? { nil }
    static func displayed(_ host: String) -> String? { nil }
    #endif
}
