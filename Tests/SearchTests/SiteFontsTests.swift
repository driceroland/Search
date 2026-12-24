import WebKit
import XCTest
@testable import Search

/// Fonts installed by hand, in a site style (SiteFonts.swift).
@MainActor
final class SiteFontsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testTheNamesAStyleGives() {
        XCTAssertEqual(SiteFonts.named(in: "body { color: red }"), [])
        let names = SiteFonts.named(in: """
            /* font-family: Commented */
            body { font-family: "Berkeley Mono", Söhne, monospace !important }
            h1 { font: italic 600 14px/1.5 'Departure Mono', serif; color: Nothere }
            h2 { font: 14px Input } :root { --code-font: "Mono Lisa" }
            """)
        for name in ["berkeley mono", "söhne", "monospace", "departure mono", "input", "mono lisa"] {
            XCTAssertTrue(names.contains(name), "\(name) in \(names)")
        }
        XCTAssertFalse(names.contains("commented"))
        XCTAssertFalse(names.contains("nothere"))
    }

    func testTheSystemsOwnFontsAreLeftToThePage() {
        XCTAssertEqual(SiteFonts.installed(["georgia", "menlo", "no such family"]).count, 0)
    }

    /// A site that lets no font in at all still wears the one handed over,
    /// and a page of another site gets nothing.
    func testAFontHandedOverIsWornWhateverTheSitesPolicy() async throws {
        let file = URL(fileURLWithPath: "/System/Library/Fonts/Supplemental/Courier New.ttf")
        let data = try Data(contentsOf: file).base64EncodedString()
        let server = try LocalPageServer(["/": .init(type: "text/html", body: """
            <meta http-equiv="Content-Security-Policy" content="font-src 'none'">
            <p><span style="font: 40px 'Handed Over', Helvetica">iiiiiiiiii</span></p>
            """)])
        defer { server.stop() }
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 400), configuration: Web.configuration(shy: true))
        web.load(URLRequest(url: server.url("/")))
        func width() async -> Double? {
            try? await web.evaluateJavaScript("document.querySelector('span')?.getBoundingClientRect().width") as? Double
        }
        for _ in 0..<200 where await width() == nil { try await Task.sleep(for: .milliseconds(25)) }
        let before = try unwrapped(await width())
        let faces = [(face: SiteFonts.Face(family: "Handed Over", file: file, weight: "400", italic: false), data: data)]
        await withCheckedContinuation { done in SiteFonts.put(faces, on: "elsewhere.example", in: web) { done.resume() } }
        try await Task.sleep(for: .milliseconds(200))
        let elsewhere = await width()
        XCTAssertEqual(elsewhere, before)
        let count = "document.fonts.size"
        let none = try await web.evaluateJavaScript(count) as? Int
        XCTAssertEqual(none, 0, "nor can it see that there was one")
        await withCheckedContinuation { done in SiteFonts.put(faces, on: server.url("/").host() ?? "", in: web) { done.resume() } }
        for _ in 0..<80 {
            if let now = await width(), now > before * 1.5 {
                // The page can see it wears a font, never the file's bytes.
                let bytes = try await web.evaluateJavaScript("""
                    [...document.fonts].some((f) => { for (const k in f) { const v = f[k];
                      if (v instanceof ArrayBuffer || ArrayBuffer.isView(v) || /^(data|blob|file):/.test(String(v))) return true; } return false; })
                    """) as? Bool
                XCTAssertEqual(bytes, false)
                return
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        let after = await width()
        XCTFail("still \(after ?? -1) wide, \(before) before")
    }

    private func unwrapped(_ value: Double?) throws -> Double { try XCTUnwrap(value) }
}
