import Foundation
#if canImport(ICU)
import ICU
#endif

/// Decode a domain for display only after IDNA validation and spoof checks.
enum InternationalDomain {
    static func isInternational(_ name: String) -> Bool {
        !name.allSatisfy(\.isASCII) || name.lowercased().split(separator: ".").contains { $0.hasPrefix("xn--") }
    }

    private enum Script: Hashable { case latin, latinExtra, cjk, hangul, arabic, hebrew, thai, devanagari }

    /// Search's own list, checked with ICU's (Hosts.safe is this one): a
    /// label is safe to show in its own letters when every one of them is
    /// from a script that can't pass for Latin — Chinese, Japanese, Korean,
    /// Arabic, Hebrew, Thai, Devanagari — or Latin with its common accents,
    /// and the scripts aren't mixed beyond Latin with Chinese, Japanese or
    /// Korean. Cyrillic, Greek, Armenian, Cherokee, IPA and the Latin
    /// letters with dots below are all left out: whole words of them can be
    /// made to look like Latin ones.
    static func scriptsAllowed(_ label: String) -> Bool {
        var scripts = Set<Script>()
        var strokes = false
        for scalar in label.unicodeScalars {
            let v = scalar.value
            switch v {
            case 0x30...0x39, 0x2D:
                continue // digits, hyphen
            case 0x61...0x7A:
                scripts.insert(.latin) // a–z
            // Latin letters that pass for plain ones are left out, as Chrome
            // leaves them out: dotless ı, kra ĸ (k), thorn þ (p), eth ð (d),
            // ŀ, ŉ and long ſ.
            case 0xF0, 0xFE, 0x131, 0x138, 0x13F, 0x140, 0x149, 0x17F:
                return false
            case 0xDF...0xF6, 0xF8...0xFF, 0x100...0x17F:
                scripts.insert(.latinExtra)
            // Kana and ideographs that are a stroke, a slash or a ring, which
            // beside Latin letters read as -, /, l or o (ー ノ 一 丨 丶 ヽ ヾ).
            case 0x30FC, 0x30CE, 0x4E00, 0x4E28, 0x4E36, 0x30FD, 0x30FE:
                strokes = true
                scripts.insert(.cjk)
            case 0x3041...0x3096, 0x309D...0x309F, 0x30A1...0x30FA, 0x30FF,
                 0x3400...0x4DBF, 0x4E00...0x9FFF:
                scripts.insert(.cjk)
            // Hangul syllables only: a lone jamo such as ᅵ reads as l or I.
            case 0xAC00...0xD7A3:
                scripts.insert(.hangul)
            case 0x0620...0x064A, 0x0660...0x0669, 0x0671...0x06D3, 0x06F0...0x06FF:
                scripts.insert(.arabic)
            case 0x05D0...0x05EA:
                scripts.insert(.hebrew)
            case 0x0E01...0x0E3A, 0x0E40...0x0E4E, 0x0E50...0x0E59:
                scripts.insert(.thai)
            case 0x0901...0x0939, 0x093C...0x094D, 0x0950, 0x0966...0x096F:
                scripts.insert(.devanagari)
            default:
                return false
            }
        }
        let latin = scripts.intersection([.latin, .latinExtra])
        let others = scripts.subtracting([.latin, .latinExtra])
        if others.count > 1 {
            return false
        }
        if strokes && !latin.isEmpty {
            return false
        }
        if others.isEmpty {
            return true
        }
        // Latin beside one other script: only beside the ones written with
        // Latin letters in everyday names (as in 東京tokyo.jp).
        return latin.isEmpty || others == [.cjk] || others == [.hangul]
    }

    #if canImport(ICU)
    private static let converter: OpaquePointer? = {
        var status = U_ZERO_ERROR
        let options = UIDNA_USE_STD3_RULES | UIDNA_CHECK_BIDI | UIDNA_CHECK_CONTEXTJ | UIDNA_CHECK_CONTEXTO
            | UIDNA_NONTRANSITIONAL_TO_ASCII | UIDNA_NONTRANSITIONAL_TO_UNICODE
        let converter = uidna_openUTS46(UInt32(options), &status)
        return status.rawValue <= 0 ? converter : nil
    }()

    static var available: Bool {
        converter != nil
    }

    static var canCheckDisplay: Bool {
        available && SpoofAPI.system != nil
    }

    static func ascii(_ name: String) -> String? {
        convert(name, toASCII: true)
    }

    static func displayed(_ host: String) -> String? {
        let ascii = host.lowercased()
        guard ascii.split(separator: ".").contains(where: { $0.hasPrefix("xn--") }),
              let api = SpoofAPI.system,
              let unicode = convert(ascii, toASCII: false),
              unicode != ascii,
              convert(unicode, toASCII: true) == ascii
        else {
            return nil
        }
        let labels = unicode.split(separator: ".").filter { !$0.allSatisfy(\.isASCII) }
        // Both: ICU's checks, and Search's own list of scripts that can't
        // pass for Latin. ICU's alone let through IPA small capitals (ɢ, ʙ),
        // Cherokee and whole Cyrillic or Greek words; opening those is a
        // separate decision.
        guard !labels.isEmpty,
              labels.allSatisfy({ scriptsAllowed(String($0)) && safe(String($0), using: api) }) else {
                  return nil
              }
        return unicode
    }

    private static func convert(_ name: String, toASCII: Bool) -> String? {
        guard let converter, name.utf8.count < 1024 else {
            return nil
        }
        var status = U_ZERO_ERROR
        var info = UIDNAInfo()
        info.size = Int16(MemoryLayout<UIDNAInfo>.size)
        var buffer = [CChar](repeating: 0, count: 1024)
        let length = name.withCString { source in
            buffer.withUnsafeMutableBufferPointer { output in
                let convert = toASCII ? uidna_nameToASCII_UTF8 : uidna_nameToUnicodeUTF8
                return convert(
                    converter,
                    source,
                    Int32(name.utf8.count),
                    output.baseAddress,
                    Int32(output.count),
                    &info,
                    &status
                )
            }
        }
        guard status.rawValue <= 0, info.errors == 0, length > 0, length < buffer.count else {
            return nil
        }
        return decode(buffer, count: length)
    }

    private static func decode(_ buffer: [CChar], count: Int32) -> String {
        String(decoding: buffer.prefix(Int(count)).lazy.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    // macOS ships ICU's spoof checker but omits uspoof.h from its SDK. Look
    // up the stable ICU C entry points, keeping a fallback if they are absent.
    private struct SpoofAPI {
        typealias Open = @convention(c) (UnsafeMutablePointer<UErrorCode>) -> OpaquePointer?
        typealias Check = @convention(c) (
            OpaquePointer,
            UnsafePointer<CChar>,
            Int32,
            UnsafeMutablePointer<Int32>?,
            UnsafeMutablePointer<UErrorCode>
        ) -> Int32
        typealias Skeleton = @convention(c) (
            OpaquePointer,
            UInt32,
            UnsafePointer<CChar>,
            Int32,
            UnsafeMutablePointer<CChar>?,
            Int32,
            UnsafeMutablePointer<UErrorCode>
        ) -> Int32

        let checker: OpaquePointer
        let check: Check
        let skeleton: Skeleton

        static let system: SpoofAPI? = {
            guard let library = dlopen("/usr/lib/libicucore.A.dylib", RTLD_LAZY | RTLD_LOCAL) else {
                return nil
            }
            guard let open = dlsym(library, "uspoof_open"),
                  let check = dlsym(library, "uspoof_checkUTF8"),
                  let skeleton = dlsym(library, "uspoof_getSkeletonUTF8")
            else {
                dlclose(library)
                return nil
            }
            var status = U_ZERO_ERROR
            guard let checker = unsafeBitCast(open, to: Open.self)(&status), status.rawValue <= 0 else {
                dlclose(library)
                return nil
            }
            // The checker and the library stay available while Search runs.
            return SpoofAPI(
                checker: checker,
                check: unsafeBitCast(check, to: Check.self),
                skeleton: unsafeBitCast(skeleton, to: Skeleton.self)
            )
        }()
    }

    private static let lookalikeLetters: Set<UInt32> = [0xF0, 0xFE, 0x131, 0x138, 0x13F, 0x140, 0x149, 0x17F]
    private static let strokes: Set<UInt32> = [0x1175, 0x30FC, 0x30CE, 0x4E00, 0x4E28, 0x4E36, 0x30FD, 0x30FE]

    private static func safe(_ label: String, using api: SpoofAPI) -> Bool {
        let scalars = label.unicodeScalars
        if scalars.contains(where: { lookalikeLetters.contains($0.value) }) {
            return false
        }
        // The script checks permit Japanese with Latin. Keep Search's
        // existing restriction on strokes that can read as Latin punctuation.
        if scalars.contains(where: { (0x61...0x7A).contains($0.value) }),
           scalars.contains(where: { strokes.contains($0.value) }) {
               return false
           }
        var status = U_ZERO_ERROR
        let inputLength = Int32(label.utf8.count)
        return label.withCString { source in
            // A fresh ICU checker uses the Highly Restrictive profile and
            // checks for invisible characters and mixed numbering systems.
            guard api.check(api.checker, source, inputLength, nil, &status) == 0,
                  status.rawValue <= 0 else {
                      return false
                  }
            var buffer = [CChar](repeating: 0, count: 1024)
            let length = buffer.withUnsafeMutableBufferPointer { output in
                api.skeleton(api.checker, 0, source, inputLength, output.baseAddress, Int32(output.count), &status)
            }
            guard status.rawValue <= 0, length > 0, length < buffer.count else {
                return false
            }
            // A dot under an otherwise ASCII look-alike can disappear at
            // address-bar sizes. Other diacritics remain in the comparison.
            let skeleton = decode(buffer, count: length).replacingOccurrences(of: "\u{0323}", with: "")
            return !skeleton.allSatisfy(\.isASCII)
        }
    }
    #else
    static let available = false
    static let canCheckDisplay = false
    static func ascii(_ name: String) -> String? {
        nil
    }
    static func displayed(_ host: String) -> String? {
        nil
    }
    #endif
}
