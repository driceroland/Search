// In a Chinese document with a downloaded Roboto, WebKit can draw the
// missing glyph for kana on a canvas (#2497). Regular map labels used it
// while the heavier street names on the very same map still worked.
//
// Probe after the web fonts arrive. An earlier measurement can be fine
// while the map still shows its initial image. Supply only the two kana
// blocks to the affected face, without changing the page's canvas methods
// or asking the network for a font.
enum CanvasKana {
    static let script = #"""
    (() => {
        if (!/^zh(?:-|$)/i.test(document.documentElement.lang) || !window.OffscreenCanvas) return;
        window.addEventListener("load", async () => {
            if (!document.querySelector("canvas")) return;
            await document.fonts.ready;
            if (![...document.fonts].some(face => face.family === "Roboto" && face.status === "loaded")) return;
            const context = new OffscreenCanvas(1, 1).getContext("2d");
            if (!context) return;
            context.font = "28px Roboto, Arial, sans-serif";
            // U+0378 is unassigned. Both syllabaries must have fallen
            // back to the same box before we change anything.
            const missing = context.measureText("\u0378");
            if (!["あ", "ア"].every(letter => {
                const glyph = context.measureText(letter);
                return glyph.width === missing.width && glyph.actualBoundingBoxAscent === missing.actualBoundingBoxAscent;
            })) return;
            try {
                const kana = new FontFace("Roboto", 'local("HiraginoSans-W3")', { unicodeRange: "U+3041-309F,U+30A0-30FF" });
                document.fonts.add(await kana.load());
            } catch {}
        }, { once: true });
    })();
    """#
}
