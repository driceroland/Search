import JavaScriptCore
import WebKit
import XCTest
@testable import Search

/// AdWalls' page script run in JavaScriptCore over a stand-in window, and
/// the sites it is for. No page, no network, nothing started. The answered
/// requests are checked in a real page by the site probe (fix-1441).
@MainActor
final class AdWallsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func context(host: String) -> JSContext {
        let context = JSContext()!
        context.exceptionHandler = { _, error in XCTFail("JS: \(error?.toString() ?? "?")") }
        context.evaluateScript("var window = this; var location = { hostname: '\(host)', href: 'https://\(host)/' };")
        return context
    }

    private func run(_ context: JSContext, _ js: String) -> JSValue { context.evaluateScript(js)! }

    /// heymatic's test, as hey_ngine.js writes it once its two script tags
    /// are in: true is the wall.
    private let heymatic = """
    (function () { var r = true, o = true;
      return r && "function" != typeof googletag.getVersion || o && ("undefined" == typeof adsbygoogle || null == adsbygoogle); })()
    """

    func testGoogleStandInsPassHeymaticsTestWhoeverSetsGoogletag() {
        let site = try! XCTUnwrap(AdWalls.site(for: "www.chimica-online.it"))
        // Without the script: the stub a site writes before gpt.js fails the test.
        let bare = context(host: "www.chimica-online.it")
        bare.evaluateScript("var googletag = googletag || { cmd: [] };")
        XCTAssertEqual(run(bare, heymatic).toBool(), true)

        for write in ["var googletag = googletag || { cmd: [] };", "window.googletag = window.googletag || { cmd: [] };",
                      "googletag = { cmd: [], apiReady: false };"] {
            let c = context(host: "www.chimica-online.it")
            c.evaluateScript(AdWalls.page(site))
            c.evaluateScript(write)
            XCTAssertEqual(run(c, heymatic).toBool(), false, write)
            // The page's own object, with its own fields, kept.
            XCTAssertEqual(run(c, "Array.isArray(googletag.cmd)").toBool(), true, write)
            XCTAssertEqual(run(c, "googletag.apiReady === true").toBool(), false, write)
        }
        // A real gpt.js's own getVersion is never replaced.
        let real = context(host: "chimica-online.it")
        real.evaluateScript(AdWalls.page(site))
        real.evaluateScript("googletag = { getVersion: function () { return 'real'; } };")
        XCTAssertEqual(run(real, "googletag.getVersion()").toString(), "real")
        // adsbygoogle: an empty queue the page pushes to as it would.
        XCTAssertEqual(run(real, "(adsbygoogle = window.adsbygoogle || []).push({}); adsbygoogle.length").toInt32(), 1)
    }

    /// Piano's test, as npttech.com/advertising.js goes about it: a checker of
    /// its own if there is none, told what to do either way, then asked.
    func testPianosTestFindsNoBlocker() throws {
        let site = try XCTUnwrap(AdWalls.site(for: "www.eltiempo.com"))
        let piano = """
        var cookie = '';
        (function (t) {
          function found() { cookie = '__adblocker=true'; } function none() { cookie = '__adblocker=false'; }
          function Checker() { this.events = []; }
          Checker.prototype = { onDetected: function (f) { this.events.push(f); return this; }, onNotDetected: function () { return this; },
                                setOptions: function () { return this; }, check: function () { this.events.forEach(function (f) { f(); }); } };
          t.BlockAdBlock = new Checker();
          if (t.blockAdBlock === undefined) t.blockAdBlock = new Checker();
          if (typeof blockAdBlock === 'undefined') { found(); } else { blockAdBlock.onDetected(found); blockAdBlock.onNotDetected(none); }
          blockAdBlock.setOptions({ baitClass: 'ad' }); blockAdBlock.check();
        })(window);
        cookie
        """
        XCTAssertEqual(run(context(host: "www.eltiempo.com"), piano).toString(), "__adblocker=true")
        let c = context(host: "www.eltiempo.com")
        c.evaluateScript(AdWalls.page(site))
        XCTAssertEqual(run(c, piano).toString(), "__adblocker=false")
        XCTAssertEqual(run(c, "typeof googletag").toString(), "undefined")
    }

    func testOtherSitesGetNothing() {
        XCTAssertNil(AdWalls.site(for: "example.com"))
        XCTAssertNil(AdWalls.site(for: "notyoumath.it"))
        for lookalike in ["eltiempo.com.evil.test", "noteltiempo.com", "eltiempo.com.co", "eltiempo.co"] {
            XCTAssertNil(AdWalls.site(for: lookalike), lookalike)
            let c = context(host: lookalike)
            c.evaluateScript(AdWalls.page(AdWalls.site(for: "eltiempo.com")!))
            XCTAssertEqual(run(c, "typeof blockAdBlock").toString(), "undefined", lookalike)
        }
        XCTAssertNil(AdWalls.site(for: nil))
        XCTAssertNotNil(AdWalls.site(for: "youmath.it"))
        XCTAssertNotNil(AdWalls.site(for: "www.youmath.it"))
        // The script itself checks the frame it runs in, too.
        let site = AdWalls.sites[0]
        let c = context(host: "example.com")
        let before = Set(run(c, "Object.getOwnPropertyNames(this)").toArray().compactMap { $0 as? String })
        c.evaluateScript(AdWalls.page(site))
        let after = Set(run(c, "Object.getOwnPropertyNames(this)").toArray().compactMap { $0 as? String })
        XCTAssertEqual(after, before)
        let lookalike = context(host: "youmath.it.example.com")
        lookalike.evaluateScript(AdWalls.page(site))
        XCTAssertEqual(run(lookalike, "typeof Object.getOwnPropertyDescriptor(window, 'googletag')").toString(), "undefined")
    }

    func testTheScriptLeavesNoNameBehindButTheTwoItStandsIn() {
        for site in AdWalls.sites {
            let host = site.hosts[0]
            let c = context(host: host)
            let before = Set(run(c, "Object.getOwnPropertyNames(this)").toArray().compactMap { $0 as? String })
            c.evaluateScript(AdWalls.page(site))
            let after = Set(run(c, "Object.getOwnPropertyNames(this)").toArray().compactMap { $0 as? String })
            XCTAssertEqual(after.subtracting(before),
                           site.google ? ["googletag", "adsbygoogle"] : ["blockAdBlock"], host)
            let source = AdWalls.page(site)
            for word in ["eval", "Function(", "webkit", "postMessage"] { XCTAssertFalse(source.contains(word), word) }
        }
    }

    func testAnsweredRequestsAreOnlyTheTestsAndEveryOneIsAnAdServerShieldBlocks() throws {
        let filters = try ["casalemedia.com", "rubiconproject.com"].map {
            try NSRegularExpression(pattern: Shield.networkFilter(for: $0))
        }
        for site in AdWalls.sites {
            for url in site.answered {
                XCTAssertTrue(url.hasPrefix("https://"), url)
                XCTAssertTrue(filters.contains { $0.firstMatch(in: url, range: NSRange(url.startIndex..., in: url)) != nil },
                              "\(url) is answered in the page only because Shield blocks it")
            }
        }
    }

    func testScriptsFollowShieldAndItsPause() {
        let shield = Shield.shared
        let was = shield.enabled
        let paused = shield.isPaused(on: "youmath.it")
        defer { shield.enabled = was; shield.pause("youmath.it", paused) }
        shield.enabled = true
        shield.pause("youmath.it", false)
        XCTAssertEqual(AdWalls.scripts(for: "youmath.it").count, 1)
        XCTAssertEqual(AdWalls.scripts(for: "example.com").count, 0)
        shield.pause("youmath.it", true)
        XCTAssertEqual(AdWalls.scripts(for: "youmath.it").count, 0)
        shield.pause("youmath.it", false)
        shield.enabled = false
        XCTAssertEqual(AdWalls.scripts(for: "youmath.it").count, 0)
    }
}
