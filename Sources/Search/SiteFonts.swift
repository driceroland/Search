import CoreText
import WebKit

// Fonts you installed yourself, in your own style for a site (SiteStyles).
//
// Pages see only the system's fonts and web fonts (Web.systemAndWebFonts),
// so that a site can't tell people apart by the fonts on their Macs. A site
// style naming such a font would then fall back to another. The fonts it
// names, and only those, are handed to the page the style is for: from
// their files, as a page's own web fonts are, and by a script rather than an
// address, so the site's rules on where fonts come from don't refuse them.
// The page learns of a font you chose to put on it, and of no other.
@MainActor
enum SiteFonts {
    struct Face: Equatable {
        let family: String
        let file: URL
        /// CSS's: "400", or "100 900" for a file that holds them all.
        let weight: String
        let italic: Bool
    }

    /// The most one file, and one style, may carry to a page. A Chinese or
    /// Japanese family is tens of megabytes, sent again on every load.
    nonisolated static let mostPerFile = 6_000_000
    nonisolated static let mostPerPage = 16_000_000

    /// Gives `web`'s page the fonts `css` names. Nothing at all happens for
    /// a style that names none, as nearly every style does.
    /// `site`: the one the style was written for (SiteStyles.host), not the
    /// view's address, which is already the next page's while that loads.
    static func hand(_ css: String?, of site: String?, to web: WKWebView) {
        guard let css, let site, css.range(of: "font", options: .caseInsensitive) != nil else { return }
        let names = named(in: css)
        guard !names.isEmpty else { return }
        Task { [weak web] in
            let ready = await loaded(names)
            guard !ready.isEmpty, let web else { return }
            put(ready, on: site, in: web)
        }
    }

    static func put(_ faces: [(face: Face, data: String)], on host: String, in web: WKWebView, then: (() -> Void)? = nil) {
        let list = faces.map { ["family": $0.face.family, "weight": $0.face.weight, "italic": $0.face.italic, "data": $0.data] as [String: Any] }
        web.callAsyncJavaScript(script, arguments: ["faces": list, "host": host], in: nil, in: Web.world) { _ in then?() }
    }

    /// Once each: a style still being written comes here on every change.
    /// Not for a page of another site come up in the meantime.
    private static let script = """
    if (!/^https?:$/.test(location.protocol) || location.hostname.toLowerCase().replace(/^www[.]/, '') !== host) return;
    const put = globalThis.__searchSiteFonts ??= new Set();
    for (const face of faces) {
      const key = [face.family, face.weight, face.italic].join('|');
      if (put.has(key)) continue;
      put.add(key);
      try {
        const bytes = Uint8Array.from(atob(face.data), letter => letter.charCodeAt(0));
        document.fonts.add(new FontFace(face.family, bytes, { weight: face.weight, style: face.italic ? 'italic' : 'normal' }));
      } catch (_) {}
    }
    """

    /// The font families a style names, lowercased: every name in a value
    /// whose property says font (font-family, font, --body-font…).
    static func named(in css: String) -> Set<String> {
        let plain = css.replacingOccurrences(of: #"/\*[\s\S]*?\*/"#, with: " ", options: .regularExpression)
        var found: Set<String> = []
        guard let values = try? NSRegularExpression(pattern: #"[\w-]*font[\w-]*\s*:\s*([^;}]+)"#, options: .caseInsensitive) else { return [] }
        for match in values.matches(in: plain, range: NSRange(plain.startIndex..., in: plain)) {
            guard let range = Range(match.range(at: 1), in: plain) else { continue }
            for part in plain[range].split(separator: ",") {
                var name = part.replacingOccurrences(of: "!important", with: "", options: .caseInsensitive)
                // The shorthand's first name has a size and more before it:
                // italic 14px/1.5 "Name", or 14px Name.
                if let quote = name.firstIndex(where: { $0 == "\"" || $0 == "'" }) {
                    name = String(name[name.index(after: quote)...].prefix { $0 != name[quote] })
                } else if let size = name.range(of: #"^.*\d[\w.%]*(\s*/\s*[\w.%]+)?\s+"#, options: .regularExpression) {
                    // Both ways: a family may end in a figure of its own.
                    found.insert(trimmed(name))
                    name.removeSubrange(size)
                }
                found.insert(trimmed(name))
            }
        }
        found.remove("")
        return found
    }

    private static func trimmed(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    // MARK: - the files

    private static var kept: (names: Set<String>, faces: [(face: Face, data: String)])?

    /// The files of the installed families among `names`, read away from the
    /// main thread. The last style's are kept: the next page of the site
    /// asks for the same.
    private static func loaded(_ names: Set<String>) async -> [(face: Face, data: String)] {
        if let kept, kept.names == names { return kept.faces }
        let faces = await Task.detached(priority: .userInitiated) { () -> [(face: Face, data: String)] in
            var room = mostPerPage
            return installed(names).compactMap { face in
                guard let size = try? face.file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                      size <= mostPerFile, size <= room, let data = try? Data(contentsOf: face.file) else { return nil }
                // A collection holds several fonts, which a page can't tell apart.
                guard data.prefix(4) != Data("ttcf".utf8) else { return nil }
                room -= size
                return (face, data.base64EncodedString())
            }
        }.value
        kept = (names, faces)
        return faces
    }

    /// The faces of the families named, those of the system left out: a page
    /// has them already.
    nonisolated static func installed(_ names: Set<String>) -> [Face] {
        let families = (CTFontManagerCopyAvailableFontFamilyNames() as? [String]) ?? []
        var faces: [Face] = []
        for family in families where names.contains(family.lowercased()) {
            let wanted = CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: family] as CFDictionary)
            let found = CTFontDescriptorCreateMatchingFontDescriptors(wanted, NSSet(object: kCTFontFamilyNameAttribute)) as? [CTFontDescriptor] ?? []
            for descriptor in found {
                guard let file = CTFontDescriptorCopyAttribute(descriptor, kCTFontURLAttribute) as? URL,
                      !file.path.hasPrefix("/System/") else { continue }
                let font = CTFontCreateWithFontDescriptor(descriptor, 12, nil)
                let face = Face(family: family, file: file, weight: weight(of: font),
                                italic: CTFontGetSymbolicTraits(font).contains(.traitItalic))
                // A variable font is listed once for each of its named looks.
                if !faces.contains(face) { faces.append(face) }
            }
        }
        // The plain ones first, should they not all fit.
        return faces.sorted { rank($0) < rank($1) }
    }

    nonisolated private static func rank(_ face: Face) -> Int {
        let weight = face.weight.contains(" ") ? 400 : Int(face.weight) ?? 400
        return abs(weight - 400) + (face.italic ? 50 : 0)
    }

    nonisolated private static func weight(of font: CTFont) -> String {
        // 'wght'
        let axes = CTFontCopyVariationAxes(font) as? [[CFString: Any]] ?? []
        if let axis = axes.first(where: { ($0[kCTFontVariationAxisIdentifierKey] as? Int) == 0x7767_6874 }),
           let least = axis[kCTFontVariationAxisMinimumValueKey] as? Double,
           let most = axis[kCTFontVariationAxisMaximumValueKey] as? Double, least < most {
            return "\(max(1, Int(least))) \(min(1000, Int(most)))"
        }
        // The font's own word for it, 100 to 900 as CSS's.
        if let table = CTFontCopyTable(font, CTFontTableTag(kCTFontTableOS2), []) as Data?, table.count >= 6 {
            let own = Int(table[table.startIndex + 4]) << 8 | Int(table[table.startIndex + 5])
            if (1...1000).contains(own) { return "\(own)" }
        }
        return CTFontGetSymbolicTraits(font).contains(.traitBold) ? "700" : "400"
    }
}
