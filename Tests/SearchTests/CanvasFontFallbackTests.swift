import WebKit
import XCTest
@testable import Search

@MainActor
final class CanvasFontFallbackTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testUseOnlyTheOverlapWithALaterCompleteFace() {
        let letters = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        let partial = CharacterSet(charactersIn: "ABC")
        let first = ("First", partial)
        let full = ("Full", letters)
        let incomplete = ("Incomplete", letters.subtracting(CharacterSet(charactersIn: "M")))
        XCTAssertEqual(CanvasFontFallback.candidates(in: [first, incomplete, full]),
                       [.init(first: 65, last: 67, face: "Full")])
        XCTAssertTrue(CanvasFontFallback.candidates(in: [full, first]).isEmpty)
        XCTAssertTrue(CanvasFontFallback.candidates(in: [first, incomplete]).isEmpty)
        XCTAssertTrue(CanvasFontFallback.script(for: []).isEmpty)
    }

    func testOnlyAConfirmedGapInALoadedFaceGetsALocalFallback() async throws {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: .zero, configuration: config)
        let script = CanvasFontFallback.script(for: [.init(first: 65, last: 67, face: "Other")])
        let result = try await web.callAsyncJavaScript("""
        async function run(gaps, {canvas=true, loaded=true, ready=true, available=true, works=false} = {}) {
            let check, added;
            const fonts = [{family: "Fixture", style: "normal", status: loaded ? "loaded" : "unloaded"}];
            fonts.add = face => { added = face; };
            fonts.check = () => ready;
            const document = {fonts, querySelector: () => canvas};
            class OffscreenCanvas {
                getContext() {
                    return {measureText(ch) {
                        const inFace = this.font.includes("Fixture");
                        const missing = ch === "\\u0378" || (gaps.includes(ch) && !(works && inFace));
                        return {width: missing ? 12 : 28, actualBoundingBoxAscent: 20};
                    }};
                }
            }
            const window = {OffscreenCanvas, addEventListener: (key, f) => { if (key === "load") check = f; }};
            class FontFace {
                constructor(family, source, options) { this.details = [family,source,options.unicodeRange].join("|"); }
                async load() { if (!available) throw Error(); return this; }
            }
            \(script)
            if (check) await check();
            return added?.details || "";
        }
        return await Promise.all([
            run("ABC"), run(""), run("AC"), run("ABC", {works:true}),
            run("ABC", {canvas:false}), run("ABC", {loaded:false}),
            run("ABC", {ready:false}), run("ABC", {available:false})
        ]);
        """, arguments: [:], in: nil, contentWorld: Web.world)
        XCTAssertEqual(result as? [String], [#"Fixture|local("Other")|U+41-43"#, "", "", "", "", "", "", ""])
    }
}
