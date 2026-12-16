import Foundation
import CoreText

/// Some canvas labels fall back to boxes even though a later font in the
/// Mac's cascade covers the whole run (#2497). The order depends on the Mac.
/// Look for partial coverage once, then check the actual rendering on the
/// page before offering a local face. No changes to canvas methods or lang.
enum CanvasFontFallback {
    struct Span: Codable, Equatable {
        let first: Int
        let last: Int
        let face: String
    }

    static let script: String = {
        guard let base = CTFontCreateUIFontForLanguage(.user, 0, nil),
              let cascade = CTFontCopyDefaultCascadeListForLanguages(base, nil) as? [CTFontDescriptor] else { return "" }
        var seen = Set<String>()
        let faces = cascade.compactMap { descriptor -> (String, CharacterSet)? in
            let font = CTFontCreateWithFontDescriptor(descriptor, 0, nil)
            let name = CTFontCopyPostScriptName(font) as String
            guard !name.hasPrefix("."), seen.insert(name).inserted else { return nil }
            return (name, CTFontCopyCharacterSet(font) as CharacterSet)
        }
        return script(for: candidates(in: faces))
    }()

    /// Among consecutive letters, consider just the prefix covered by the
    /// first matching face when another face covers the entire run. The
    /// rest already falls through to a later face. Skip singletons since
    /// we need at least two distinct glyphs to confirm a failure.
    static func candidates(in faces: [(String, CharacterSet)]) -> [Span] {
        var result: [Span] = []
        var run: [Unicode.Scalar] = []
        for code in UInt16.min...UInt16.max {
            if let letter = Unicode.Scalar(code), CharacterSet.letters.contains(letter) {
                run.append(letter)
                continue
            }
            guard !run.isEmpty else { continue }
            defer { run.removeAll(keepingCapacity: true) }
            guard let first = run.first, let last = run.last,
                  let initial = faces.first(where: { $0.1.contains(first) }),
                  !initial.1.contains(last) else { continue }
            let prefix = run.prefix(while: initial.1.contains)
            guard prefix.count >= 2, let end = prefix.last,
                  let full = faces.first(where: { run.allSatisfy($0.1.contains) }) else { continue }
            result.append(Span(first: Int(first.value), last: Int(end.value), face: full.0))
        }
        return result
    }

    static func script(for spans: [Span]) -> String {
        guard !spans.isEmpty, let data = try? JSONEncoder().encode(spans) else { return "" }
        return #"""
        (() => {
            if (!window.OffscreenCanvas) return;
            window.addEventListener("load", async () => {
                if (!document.querySelector("canvas")) return;
                await document.fonts.ready;
                const families = new Set([...document.fonts]
                    .filter(f => f.status === "loaded" && f.style === "normal").map(f => f.family));
                if (!families.size) return;
                const context = new OffscreenCanvas(1, 1).getContext("2d");
                if (!context) return;
                const metrics = code => {
                    const m = context.measureText(String.fromCodePoint(code));
                    return [m.width, m.actualBoundingBoxAscent, m.actualBoundingBoxDescent, m.actualBoundingBoxRight].join("/");
                };
                // Don't ask for the unassigned glyph unless the endpoints
                // already look identical. A cold missing-glyph lookup is slow.
                function broken(ranges) {
                    let box;
                    return ranges.filter(({first, last}) => {
                        const sample = metrics(first);
                        if (sample !== metrics(last)) return false;
                        box ??= metrics(0x0378);
                        if (sample !== box) return false;
                        for (let i = first + 1; i < last; ++i) if (metrics(i) !== box) return false;
                        return true;
                    });
                }
                context.font = "1em sans-serif";
                const gaps = broken(\#(String(decoding: data, as: UTF8.self)));
                if (!gaps.length) return;
                const letters = gaps.map(({first, last}) => {
                    let text = "";
                    for (let i = first; i <= last; ++i) text += String.fromCodePoint(i);
                    return text;
                }).join("");
                const loading = [];
                for (const family of families) {
                    const font = "1em " + JSON.stringify(family) + ", sans-serif";
                    if (!document.fonts.check(font, letters)) continue;
                    context.font = font;
                    const parts = new Map();
                    for (const {first, last, face} of broken(gaps)) {
                        if (!parts.has(face)) parts.set(face, []);
                        parts.get(face).push("U+" + first.toString(16) + "-" + last.toString(16));
                    }
                    for (const [name, ranges] of parts) {
                        try {
                            const face = new FontFace(family, "local(" + JSON.stringify(name) + ")", { unicodeRange: ranges.join(",") });
                            loading.push(face.load());
                        } catch {}
                    }
                }
                for (const result of await Promise.allSettled(loading)) {
                    if (result.status === "fulfilled") document.fonts.add(result.value);
                }
            }, { once: true });
        })();
        """#
    }
}
