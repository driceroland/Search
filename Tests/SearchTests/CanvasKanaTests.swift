import WebKit
import XCTest
@testable import Search

@MainActor
final class CanvasKanaTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    /// Model the metrics returned by affected and unaffected systems.
    /// No connection to a font server or a particular map is needed.
    func testOnlyAnAffectedCanvasGetsTheLocalKanaRange() async throws {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: .zero, configuration: config)
        let result = try await web.callAsyncJavaScript("""
        async function run(lang, canvas, loaded, missing, available = true) {
            let check, added;
            const fonts = loaded ? [{ family: "Roboto", status: "loaded" }] : [];
            fonts.add = face => { added = face; };
            const document = { documentElement: { lang }, fonts, querySelector: () => canvas };
            class OffscreenCanvas {
                getContext() {
                    return { measureText: ch => ({
                        width: ch === "\\u0378" || missing.includes(ch) ? 12 : 28,
                        actualBoundingBoxAscent: 20
                    }) };
                }
            }
            const window = { OffscreenCanvas, addEventListener: (key, f) => { if (key === "load") check = f; } };
            class FontFace {
                constructor(family, source, options) { this.range = options.unicodeRange; }
                async load() { if (!available) throw Error(); return this; }
            }
            \(CanvasKana.script)
            if (check) await check();
            return added?.range || "";
        }
        return await Promise.all([
            run("zh-TW", true, true, "あア"),
            run("zh-Hant", true, true, ""),
            run("zh", true, true, "あ"),
            run("zh", true, false, "あア"),
            run("zh", false, true, "あア"),
            run("ja", true, true, "あア"),
            run("zh", true, true, "あア", false)
        ]);
        """, arguments: [:], in: nil, contentWorld: Web.world)
        XCTAssertEqual(result as? [String], ["U+3041-309F,U+30A0-30FF", "", "", "", "", "", ""])
    }
}
