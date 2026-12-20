import JavaScriptCore
import WebKit
import XCTest
@testable import Search

/// YouTubeAds' page script run in JavaScriptCore over a stand-in window (a
/// location, a Response with json()), its rules matched and compiled. No
/// page, no network, nothing started.
@MainActor
final class YouTubeAdsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    /// A context where `location.hostname` is `host`, `window` is the global
    /// object, and Response.prototype.json parses a stored text.
    private func context(host: String) -> JSContext {
        let context = JSContext()!
        context.exceptionHandler = { _, error in XCTFail("JS: \(error?.toString() ?? "?")") }
        context.evaluateScript("""
        var window = this;
        var location = { hostname: \(YouTubeAds.hostList([host]).dropFirst().dropLast()) };
        function Response(text) { this.text_ = text; }
        Response.prototype.json = function () { var t = this.text_; return Promise.resolve().then(function () { return JSON.parse.call(JSON, t); }); };
        var nativeParse = JSON.parse;
        """)
        return context
    }

    private let answer = """
    {"responseContext":{},"playabilityStatus":{"status":"OK"},
     "streamingData":{"formats":[{"itag":18}]},"videoDetails":{"videoId":"x"},
     "adPlacements":[{"a":1}],"playerAds":[{"b":2}],"adSlots":[{"c":3}],"adBreakHeartbeatParams":"h",
     "captions":{"k":1}}
    """

    private func run(_ context: JSContext, _ js: String) -> JSValue {
        context.evaluateScript(js)!
    }

    func testPlayerAnswerLosesItsAdsAndKeepsEverythingElse() {
        let c = context(host: "www.youtube.com")
        c.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts))
        c.setObject(answer, forKeyedSubscript: "answer" as NSString)
        let keys = run(c, "Object.keys(JSON.parse(answer)).sort().join(',')").toString()
        XCTAssertEqual(keys, "captions,playabilityStatus,responseContext,streamingData,videoDetails")
        XCTAssertEqual(run(c, "JSON.parse(answer).streamingData.formats[0].itag").toInt32(), 18)
    }

    func testResponseJsonIsPrunedToo() {
        let c = context(host: "music.youtube.com")
        c.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts))
        c.setObject(answer, forKeyedSubscript: "answer" as NSString)
        c.evaluateScript("var got; new Response(answer).json().then(function (v) { got = v; });")
        // JSC drains its microtasks once the evaluation returns.
        XCTAssertEqual(run(c, "typeof got").toString(), "object")
        XCTAssertEqual(run(c, "'adPlacements' in got || 'playerAds' in got").toBool(), false)
        XCTAssertEqual(run(c, "got.videoDetails.videoId").toString(), "x")
    }

    func testNestedPlayerResponseAndArraysOfThem() {
        let c = context(host: "m.youtube.com")
        c.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts))
        c.setObject(
            "[{\"playerResponse\":\(answer)},{\"response\":{\"responseContext\":{},\"adSlots\":[1]}}]",
            forKeyedSubscript: "answer" as NSString
        )
        XCTAssertEqual(run(c, "'adPlacements' in JSON.parse(answer)[0].playerResponse").toBool(), false)
        XCTAssertEqual(run(c, "'streamingData' in JSON.parse(answer)[0].playerResponse").toBool(), true)
    }

    func testInlineInitialPlayerResponseGoesThroughTheSetter() {
        let c = context(host: "www.youtube-nocookie.com")
        c.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts))
        // As YouTube's own page script writes it.
        c.evaluateScript("var ytInitialPlayerResponse = \(answer);")
        XCTAssertEqual(run(c, "'adPlacements' in ytInitialPlayerResponse").toBool(), false)
        XCTAssertEqual(run(c, "window.ytInitialPlayerResponse.streamingData.formats.length").toInt32(), 1)
    }

    func testOtherShapesAndOtherSitesAreUntouched() {
        // Not YouTube's shape: a key named adSlots elsewhere is the page's own.
        let c = context(host: "www.youtube.com")
        c.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts))
        XCTAssertEqual(run(c, "JSON.parse('{\"adSlots\":[1],\"x\":1}').adSlots.length").toInt32(), 1)
        XCTAssertEqual(run(c, "JSON.parse('[1,2]').length").toInt32(), 2)
        XCTAssertEqual(run(c, "JSON.parse('\"s\"')").toString(), "s")
        XCTAssertEqual(
            run(c, "JSON.parse('{\"a\":2}', function (k, v) { return k === 'a' ? v * 2 : v; }).a").toInt32(),
            4
        )
        var threw = run(c, "try { JSON.parse('{'); false } catch (e) { e instanceof SyntaxError }").toBool()
        XCTAssertTrue(threw)
        // The function keeps a native one's shape.
        XCTAssertEqual(run(c, "JSON.parse.name + JSON.parse.length").toString(), "parse2")
        threw = run(c, "try { new JSON.parse('1'); false } catch (e) { e instanceof TypeError }").toBool()
        XCTAssertTrue(threw)

        let other = context(host: "example.com")
        other.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts))
        XCTAssertEqual(run(other, "JSON.parse === nativeParse").toBool(), true)
        XCTAssertEqual(
            run(other, "Object.getOwnPropertyDescriptor(window, 'ytInitialPlayerResponse') === undefined").toBool(),
            true
        )
        let lookalike = context(host: "accounts.youtube.com")
        lookalike.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts))
        XCTAssertEqual(run(lookalike, "JSON.parse === nativeParse").toBool(), true)
    }

    func testTheScriptLeavesNoNameBehind() {
        let c = context(host: "www.youtube.com")
        let before = Set(run(c, "Object.getOwnPropertyNames(this)").toArray().compactMap { $0 as? String })
        c.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts))
        let after = Set(run(c, "Object.getOwnPropertyNames(this)").toArray().compactMap { $0 as? String })
        XCTAssertEqual(after.subtracting(before), ["ytInitialPlayerResponse", "ytInitialData", "ytcfg"])
        XCTAssertFalse(YouTubeAds.page(hosts: YouTubeAds.hosts).contains("eval"))
        XCTAssertFalse(YouTubeAds.page(hosts: YouTubeAds.hosts).contains("Function("))
        XCTAssertFalse(YouTubeAds.page(hosts: YouTubeAds.hosts).contains("webkit"))
    }

    func testSkipperMutesAnAdAtItsOwnSpeedThenPutsTheSoundBack() {
        let c = context(host: "www.youtube.com")
        c.evaluateScript("""
        function HTMLVideoElement() { this.muted = false; this.playbackRate = 1.5; this.player = null; }
        HTMLVideoElement.prototype.closest = function () { return this.player; };
        var heard = {};
        var document = { addEventListener: function (t, f, capture) { (heard[t] = heard[t] || []).push(f); } };
        function fire(t, v) { (heard[t] || []).forEach(function (f) { f({ target: v }); }); }
        var shown = {};
        var player = { classList: { contains: function (c) { return !!shown[c]; } } };
        var v = new HTMLVideoElement(); v.player = player;
        """)
        c.evaluateScript(YouTubeAds.skipper(hosts: YouTubeAds.hosts))
        c.evaluateScript("fire('playing', v)")
        XCTAssertEqual(run(c, "v.muted + ' ' + v.playbackRate").toString(), "false 1.5", "no ad: untouched")
        c.evaluateScript("shown['ad-showing'] = true; v.playbackRate = 1; fire('timeupdate', v)")
        // Muted, never sped up: the player calls a pre-roll that plays in
        // under 40% of its length a blocker (#1752).
        XCTAssertEqual(run(c, "v.muted + ' ' + v.playbackRate").toString(), "true 1")
        c.evaluateScript("shown['ad-showing'] = false; v.playbackRate = 1.5; fire('playing', v)")
        XCTAssertEqual(
            run(c, "v.muted + ' ' + v.playbackRate").toString(),
            "false 1.5",
            "the video's own sound and speed"
        )
        // Muted before the ad: still muted after.
        c
            .evaluateScript(
                "v.muted = true; shown['ad-showing'] = true; fire('playing', v); shown['ad-showing'] = false; fire('playing', v)"
            )
        XCTAssertEqual(run(c, "v.muted").toBool(), true)
        // A video outside YouTube's player is never touched.
        c.evaluateScript("var w = new HTMLVideoElement(); fire('playing', w)")
        XCTAssertEqual(run(c, "w.muted + ' ' + w.playbackRate").toString(), "false 1.5")
        XCTAssertFalse(YouTubeAds.skipper(hosts: YouTubeAds.hosts).contains("playbackRate"))
    }

    /// A video opened inside the page (idea 1487): its player answer loses
    /// its pre-roll, and the stream then held it black for the ad's length.
    /// Once the page is that video's and the player has it, a video not
    /// playing yet is started again through the player, once; one playing,
    /// one with no ad taken out, and a playlist's are left alone.
    func testVideoOpenedInsideThePageIsStartedAgainOnce() {
        let c = context(host: "www.youtube.com")
        c.evaluateScript("""
        location.pathname = '/results'; location.search = '?search_query=a';
        function URLSearchParams(q) { var m = {}; String(q).replace(/^\\?/, '').split('&').forEach(function (kv) { var p = kv.split('='); if (p[0]) m[p[0]] = p[1] || ''; }); this.m = m; }
        URLSearchParams.prototype.get = function (k) { return k in this.m ? this.m[k] : null; };
        var timers = [], clock = 1e12;
        Date.now = function () { return clock; };
        function setTimeout(f) { timers.push(f); }
        function tick() { clock += 100; var now = timers; timers = []; now.forEach(function (f) { f(); }); }
        function wait(ms) { for (var i = 0; i < ms / 100; i++) tick(); }
        var loads = [];
        var video = { paused: false, readyState: 0, currentTime: 0 };
        var shown = null;
        var player = {
          getVideoData: function () { return { video_id: shown }; },
          loadVideoById: function (id, at) { loads.push(id + '@' + at); },
          querySelector: function () { return video; }
        };
        var document = { getElementById: function (id) { return id === 'movie_player' ? player : null; },
                         addEventListener: function () {} };
        function answer(id, ads) {
          var a = { responseContext: {}, playabilityStatus: { status: 'OK' }, videoDetails: { videoId: id } };
          if (ads) a.adPlacements = [{ a: 1 }];
          return JSON.stringify(a);
        }
        """)
        c.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts))
        // The answer comes while the page still shows the results.
        c.evaluateScript("new Response(answer('x', true)).json(); tick();")
        XCTAssertEqual(run(c, "loads.length").toInt32(), 0, "not that video's page yet")
        c.evaluateScript("location.pathname = '/watch'; location.search = '?v=x&t=7'; tick();")
        XCTAssertEqual(run(c, "loads.length").toInt32(), 0, "the player doesn't have it yet")
        c.evaluateScript("shown = 'x'; wait(700);")
        XCTAssertEqual(run(c, "loads.length").toInt32(), 0, "given a second to start on its own")
        c.evaluateScript("wait(400);")
        XCTAssertEqual(run(c, "loads.join()").toString(), "x@7", "held: started again, at the page's own t")
        // The player's own answer for the video started again: left alone.
        c.evaluateScript("JSON.parse(answer('x', true)); tick(); tick();")
        XCTAssertEqual(run(c, "loads.length").toInt32(), 1)

        // Already playing: nothing held.
        c.evaluateScript("""
        location.search = '?v=y'; shown = 'y'; video = { paused: false, readyState: 4, currentTime: 3 };
        JSON.parse(answer('y', true)); wait(3000);
        """)
        XCTAssertEqual(run(c, "loads.length").toInt32(), 1)
        // No pre-roll taken out: nothing to start again.
        c
            .evaluateScript(
                "location.search = '?v=z'; shown = 'z'; video = { paused: false, readyState: 0, currentTime: 0 }; JSON.parse(answer('z', false)); wait(3000);"
            )
        XCTAssertEqual(run(c, "loads.length").toInt32(), 1)
        // A playlist's video: loadVideoById would lose the list.
        c.evaluateScript("location.search = '?v=w&list=PL1'; shown = 'w'; JSON.parse(answer('w', true)); wait(3000);")
        XCTAssertEqual(run(c, "loads.length").toInt32(), 1)
        // Never there: the watch gives up, nothing left running.
        c.evaluateScript("JSON.parse(answer('q', true)); tick();")
        XCTAssertEqual(run(c, "timers.length").toInt32(), 1)
        c.evaluateScript("clock += 16000; tick();")
        XCTAssertEqual(run(c, "timers.length + loads.length").toInt32(), 1)

        // Starting on its own within the second: left alone.
        c.evaluateScript("""
        location.search = '?v=s'; shown = 's'; video = { paused: false, readyState: 0, currentTime: 0 };
        JSON.parse(answer('s', true)); wait(600);
        video = { paused: false, readyState: 4, currentTime: 0.5 }; wait(3000);
        """)
        XCTAssertEqual(run(c, "loads.length").toInt32(), 1)
        // Held, no t: started where YouTube would start it, not at 0.
        c
            .evaluateScript(
                "location.search = '?v=r'; shown = 'r'; video = { paused: false, readyState: 0, currentTime: 0 }; loads2 = []; player.loadVideoById = function (a) { loads2.push(typeof a === 'object' ? 'obj:' + a.videoId : a); }; JSON.parse(answer('r', true)); wait(2500);"
            )
        XCTAssertEqual(run(c, "loads2.join()").toString(), "obj:r")
        // A live stream is never started again.
        c
            .evaluateScript(
                "location.search = '?v=l'; shown = 'l'; loads2 = []; JSON.parse(JSON.stringify({ responseContext: {}, adPlacements: [1], videoDetails: { videoId: 'l', isLive: true } })); wait(3000);"
            )
        XCTAssertEqual(run(c, "loads2.length").toInt32(), 0)
        // A throw from the player mid-way doesn't end the watch.
        c
            .evaluateScript(
                "location.search = '?v=e'; shown = 'e'; var flaky = 3; var good = player.getVideoData; player.getVideoData = function () { if (flaky-- > 0) throw 1; return { video_id: 'e' }; }; JSON.parse(answer('e', true)); wait(3000); player.getVideoData = good;"
            )
        XCTAssertEqual(run(c, "loads2.join()").toString(), "obj:e")
    }

    func testShortsOpenedInsideThePageIsStartedAgainOnce() {
        let c = context(host: "www.youtube.com")
        c.evaluateScript("""
        location.pathname = '/shorts/first'; location.search = '';
        function URLSearchParams(q) { var m = {}; String(q).replace(/^\\?/, '').split('&').forEach(function (kv) { var p = kv.split('='); if (p[0]) m[p[0]] = p[1] || ''; }); this.m = m; }
        URLSearchParams.prototype.get = function (k) { return k in this.m ? this.m[k] : null; };
        var timers = [], clock = 1e12;
        Date.now = function () { return clock; };
        function setTimeout(f) { timers.push(f); }
        function tick() { clock += 100; var now = timers; timers = []; now.forEach(function (f) { f(); }); }
        function wait(ms) { for (var i = 0; i < ms / 100; i++) tick(); }
        var loads = [];
        var video = { paused: false, readyState: 0, currentTime: 0 };
        var shown = null;
        var player = {
          getVideoData: function () { return { video_id: shown }; },
          loadVideoById: function (a) { loads.push(typeof a === 'object' ? 'obj:' + a.videoId : a); },
          querySelector: function () { return video; }
        };
        var document = {
          getElementById: function (id) { return id === 'shorts-player' || id === 'movie_player' ? player : null; },
          addEventListener: function () {}
        };
        function answer(id, ads) {
          var a = { responseContext: {}, playabilityStatus: { status: 'OK' }, videoDetails: { videoId: id } };
          if (ads) a.adPlacements = [{ a: 1 }];
          return JSON.stringify(a);
        }
        """)
        c.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts))
        c.evaluateScript("new Response(answer('next', true)).json(); tick();")
        XCTAssertEqual(run(c, "loads.length").toInt32(), 0)
        c.evaluateScript("location.pathname = '/shorts/next'; shown = 'next'; wait(700);")
        XCTAssertEqual(run(c, "loads.length").toInt32(), 0)
        c.evaluateScript("wait(400);")
        XCTAssertEqual(run(c, "loads.join()").toString(), "obj:next")
        c
            .evaluateScript(
                "location.pathname = '/shorts/live'; shown = 'live'; loads = []; video = { paused: false, readyState: 4, currentTime: 2 }; JSON.parse(answer('live', true)); wait(3000);"
            )
        XCTAssertEqual(run(c, "loads.length").toInt32(), 0)
    }

    /// Prefetched thumbnails filling the watch cap, a reused <video> briefly
    /// holding the previous video's currentTime on a related click, and a
    /// cached prefetch navigated to >15s later via yt-navigate-finish all
    /// still restart a video held black (#2028).
    func testPrefetchCapReusedVideoAndLateNavigateStillRestartHeldVideo() {
        let c = context(host: "www.youtube.com")
        c.evaluateScript("""
        location.pathname = '/'; location.search = '';
        function URLSearchParams(q) { var m = {}; String(q).replace(/^\\?/, '').split('&').forEach(function (kv) { var p = kv.split('='); if (p[0]) m[p[0]] = p[1] || ''; }); this.m = m; }
        URLSearchParams.prototype.get = function (k) { return k in this.m ? this.m[k] : null; };
        var timers = [], clock = 1e12, listeners = {};
        Date.now = function () { return clock; };
        function setTimeout(f) { timers.push(f); }
        function tick() { clock += 100; var now = timers; timers = []; now.forEach(function (f) { f(); }); }
        function wait(ms) { for (var i = 0; i < ms / 100; i++) tick(); }
        var loads = [], shown = null;
        var video = { paused: false, readyState: 0, currentTime: 0, videoWidth: 0 };
        var player = {
          getVideoData: function () { return { video_id: shown }; },
          loadVideoById: function (a) { loads.push(typeof a === 'object' ? a.videoId : a); },
          querySelector: function () { return video; }
        };
        var document = {
          getElementById: function (id) { return id === 'movie_player' ? player : null; },
          addEventListener: function (n, f) { (listeners[n] = listeners[n] || []).push(f); }
        };
        window.addEventListener = function (n, f) { (listeners[n] = listeners[n] || []).push(f); };
        function emit(n) { (listeners[n] || []).forEach(function (f) { f(); }); }
        function answer(id) {
          return JSON.stringify({ responseContext: {}, playabilityStatus: { status: 'OK' },
                                  adPlacements: [{ a: 1 }], videoDetails: { videoId: id } });
        }
        """)
        c.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts))

        // 1. Three prefetched Home thumbnails fill watching; clicking a 4th must evict a stale prefetch and kick.
        c.evaluateScript("""
        JSON.parse(answer('p1')); JSON.parse(answer('p2')); JSON.parse(answer('p3'));
        location.pathname = '/watch'; location.search = '?v=clicked4'; shown = 'clicked4';
        JSON.parse(answer('clicked4'));
        wait(1500);
        """)
        XCTAssertEqual(
            run(c, "loads.join()").toString(),
            "clicked4",
            "4th video clicked past 3 prefetches must not be dropped"
        )

        // 2. Related click reuses <video>: briefly holds previous video's readyState=4 & currentTime=12 before emptying to black.
        c.evaluateScript("""
        loads = [];
        location.search = '?v=rel1'; shown = 'rel1';
        video = { paused: false, readyState: 4, currentTime: 12, videoWidth: 1280 };
        JSON.parse(answer('rel1'));
        wait(200);
        video = { paused: false, readyState: 0, currentTime: 0, videoWidth: 0 };
        wait(1500);
        """)
        XCTAssertEqual(
            run(c, "loads.join()").toString(),
            "rel1",
            "transient previous-video state on related click must not abort watch"
        )

        // 3. Video prefetched 20s ago (past the 15s watch window), then clicked via SPA navigation (yt-navigate-finish).
        c.evaluateScript("""
        loads = [];
        location.pathname = '/'; location.search = ''; shown = null;
        JSON.parse(answer('cached1'));
        clock += 20000; tick();
        location.pathname = '/watch'; location.search = '?v=cached1'; shown = 'cached1';
        video = { paused: false, readyState: 0, currentTime: 0, videoWidth: 0 };
        emit('yt-navigate-finish');
        wait(1500);
        """)
        XCTAssertEqual(
            run(c, "loads.join()").toString(),
            "cached1",
            "cached prefetch navigated to >15s later must still restart"
        )

        // 4. Black video with readyState=4 & currentTime>0 but videoWidth===0 (no decoded picture) still restarts.
        c.evaluateScript("""
        loads = [];
        location.search = '?v=blackpic'; shown = 'blackpic';
        video = { paused: false, readyState: 4, currentTime: 1.2, videoWidth: 0 };
        JSON.parse(answer('blackpic'));
        wait(1500);
        """)
        XCTAssertEqual(
            run(c, "loads.join()").toString(),
            "blackpic",
            "zero-width black video must not count as playing"
        )
    }

    /// A video the person paused is theirs: neither the watch after a click
    /// nor the full load's retry starts it again (#2051 review).
    func testAVideoThePersonPausedIsNeverRestarted() {
        let c = context(host: "www.youtube.com")
        c.evaluateScript("""
        location.pathname = '/'; location.search = '';
        function URLSearchParams(q) { var m = {}; String(q).replace(/^\\?/, '').split('&').forEach(function (kv) { var p = kv.split('='); if (p[0]) m[p[0]] = p[1] || ''; }); this.m = m; }
        URLSearchParams.prototype.get = function (k) { return k in this.m ? this.m[k] : null; };
        var timers = [], clock = 1e12, listeners = {};
        Date.now = function () { return clock; };
        function setTimeout(f) { timers.push(f); }
        function tick() { clock += 100; var now = timers; timers = []; now.forEach(function (f) { f(); }); }
        function wait(ms) { for (var i = 0; i < ms / 100; i++) tick(); }
        var loads = [], shown = null;
        var video = { paused: false, readyState: 0, currentTime: 0, videoWidth: 0 };
        var player = {
          getVideoData: function () { return { video_id: shown }; },
          loadVideoById: function (a) { loads.push(typeof a === 'object' ? a.videoId : a); },
          querySelector: function () { return video; }
        };
        var document = {
          getElementById: function (id) { return id === 'movie_player' ? player : null; },
          addEventListener: function (n, f) { (listeners[n] = listeners[n] || []).push(f); }
        };
        window.addEventListener = function (n, f) { (listeners[n] = listeners[n] || []).push(f); };
        function emit(n) { (listeners[n] || []).forEach(function (f) { f(); }); }
        function answer(id) {
          return JSON.stringify({ responseContext: {}, playabilityStatus: { status: 'OK' },
                                  adPlacements: [{ a: 1 }], videoDetails: { videoId: id } });
        }
        """)
        c.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts))

        // Clicked, played a moment, then paused: no restart.
        c.evaluateScript("""
        location.pathname = '/watch'; location.search = '?v=paused1'; shown = 'paused1';
        video = { paused: false, readyState: 4, currentTime: 0.1, videoWidth: 1280 };
        JSON.parse(answer('paused1'));
        wait(200);
        video = { paused: true, readyState: 4, currentTime: 0.2, videoWidth: 1280 };
        wait(3000);
        """)
        XCTAssertEqual(run(c, "loads.join()").toString(), "", "paused after playing briefly: not restarted")

        // A full load kicked once, then paused before the retry: no second kick.
        c.evaluateScript("""
        loads = [];
        location.search = '?v=full1'; shown = 'full1';
        video = { paused: false, readyState: 0, currentTime: 0, videoWidth: 0 };
        JSON.parse(answer('full1'));
        emit('DOMContentLoaded');
        wait(300);
        video = { paused: true, readyState: 4, currentTime: 5, videoWidth: 1280 };
        wait(4000);
        """)
        XCTAssertEqual(run(c, "loads.join()").toString(), "full1", "kicked once, then left paused")
    }

    /// YouTube's own `var ytcfg = {d, get, set}`, as its watch page writes
    /// it: the SABR enforcement flag goes off wherever set() puts it, and
    /// every other flag and value stays as set.
    func testSabrEnforcementFlagIsTurnedOffInYouTubesConfig() {
        let c = context(host: "www.youtube.com")
        c.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts))
        c.evaluateScript("""
        var ytcfg={d:function(){return window.yt&&yt.config_||ytcfg.data_||(ytcfg.data_={})},get:function(k,o){return k in ytcfg.d()?ytcfg.d()[k]:o},set:function(){var a=arguments;if(a.length>1)ytcfg.d()[a[0]]=a[1];else{var k;for(k in a[0])ytcfg.d()[k]=a[0][k]}}};
        window.ytcfg.set('EMERGENCY_BASE_URL', '/error_204');
        ytcfg.set({"WEB_PLAYER_CONTEXT_CONFIGS":{"WEB_PLAYER_CONTEXT_CONFIG_ID_KEVLAR_WATCH":{"serializedExperimentFlags":"a=true&html5_enable_t1_enf_on_sabr=true&b=1","jsUrl":"/s/player/x/base.js"}},"EXPERIMENT_FLAGS":{"html5_enable_t1_enf_on_sabr":true,"kept":true}});
        """)
        let flags = run(
            c,
            "ytcfg.get('WEB_PLAYER_CONTEXT_CONFIGS').WEB_PLAYER_CONTEXT_CONFIG_ID_KEVLAR_WATCH.serializedExperimentFlags"
        ).toString()
        XCTAssertEqual(flags, "a=true&html5_enable_t1_enf_on_sabr=false&b=1")
        XCTAssertEqual(run(c, "ytcfg.get('EXPERIMENT_FLAGS').html5_enable_t1_enf_on_sabr").toBool(), false)
        XCTAssertEqual(run(c, "ytcfg.get('EXPERIMENT_FLAGS').kept").toBool(), true)
        XCTAssertEqual(run(c, "ytcfg.get('EMERGENCY_BASE_URL')").toString(), "/error_204")
        XCTAssertEqual(
            run(c, "ytcfg.get('WEB_PLAYER_CONTEXT_CONFIGS').WEB_PLAYER_CONTEXT_CONFIG_ID_KEVLAR_WATCH.jsUrl")
                .toString(),
            "/s/player/x/base.js"
        )
        XCTAssertEqual(run(c, "ytcfg.get('missing', 7)").toInt32(), 7)

        // Not YouTube: the page's own ytcfg is its own.
        let other = context(host: "example.com")
        other.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts))
        XCTAssertEqual(run(other, "Object.getOwnPropertyDescriptor(window, 'ytcfg') === undefined").toBool(), true)
    }

    /// The player's request for a video goes out asking for one with no
    /// ad schedule (#2028): the ask appended to its params and a referer
    /// mark, nothing else. Only on YouTube's website clients and its
    /// /youtubei/v1/player path. An answer that isn't OK is replaced, for
    /// that request alone, by the request sent again as it came.
    private func askingContext(asks: Bool = true) -> JSContext {
        let c = context(host: "www.youtube.com")
        c.evaluateScript("""
        function URL(u, base) {
          var s = String(u), at = s.indexOf('://');
          if (at < 0) { this.hostname = String(base).split('/')[2]; this.pathname = s.split('?')[0]; return; }
          var rest = s.slice(at + 3), slash = rest.indexOf('/');
          this.hostname = slash < 0 ? rest : rest.slice(0, slash);
          this.pathname = slash < 0 ? '/' : rest.slice(slash).split('?')[0];
        }
        var B = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
        window.btoa = function (s) {
          var out = '';
          for (var i = 0; i < s.length; i += 3) {
            var a = s.charCodeAt(i), b = s.charCodeAt(i + 1), c = s.charCodeAt(i + 2);
            out += B[a >> 2] + B[((a & 3) << 4) | (isNaN(b) ? 0 : b >> 4)]
              + (isNaN(b) ? '=' : B[((b & 15) << 2) | (isNaN(c) ? 0 : c >> 6)]) + (isNaN(c) ? '=' : B[c & 63]);
          }
          return out;
        };
        window.atob = function (s) {
          var out = '', bits = 0, n = 0;
          for (var i = 0; i < s.length && s[i] !== '='; i++) {
            var v = B.indexOf(s[i]); if (v < 0) throw new Error('bad');
            bits = (bits << 6) | v; n += 6;
            if (n >= 8) { n -= 8; out += String.fromCharCode((bits >> n) & 255); }
          }
          return out;
        };
        location.href = 'https://www.youtube.com/watch?v=a';
        var sent = [], answers = [];
        function reply(status, playability) {
          var text = JSON.stringify({ responseContext: {}, playabilityStatus: { status: playability } });
          return { status: status, ok: status >= 200 && status < 300, text_: text,
                   clone: function () { var t = this.text_; return { text: function () { return Promise.resolve(t); } }; } };
        }
        window.fetch = function (input, init) {
          sent.push({ url: input, body: init && init.body, method: init && init.method, signal: init && init.signal });
          return Promise.resolve(answers.length ? answers.shift() : reply(200, 'OK'));
        };
        var got;
        function ask(body) { got = undefined; window.fetch('/youtubei/v1/player?prettyPrint=false', { method: 'POST', body: body, signal: 's' }).then(function (r) { got = r; }); }
        function request(client, id, params) {
          var o = { context: { client: { clientName: client, clientVersion: '2.2' }, user: { lockedSafetyMode: false } },
            videoId: id, racyCheckOk: true,
            playbackContext: { contentPlaybackContext: { referer: 'https://www.youtube.com/watch?v=a', html5Preference: 'HTML5_PREF_WANTS' } } };
          if (params !== undefined) o.params = params;
          return JSON.stringify(o);
        }
        """)
        c.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts, asks: asks))
        return c
    }

    func testPlayerRequestAsksForTheVideoWithNoAds() {
        let c = askingContext()
        c.evaluateScript("ask(request('WEB', 'v1'));")
        XCTAssertEqual(run(c, "sent.length").toInt32(), 1)
        c.evaluateScript("var body = JSON.parse(sent[0].body);")
        XCTAssertEqual(run(c, "body.params").toString(), YouTubeAds.askParams)
        XCTAssertEqual(
            run(c, "body.playbackContext.contentPlaybackContext.referer").toString(),
            "https://www.youtube.com/watch?v=a#reloadxhr"
        )
        XCTAssertEqual(
            run(
                c,
                "body.videoId + ',' + body.context.client.clientName + ',' + body.racyCheckOk + ',' + body.playbackContext.contentPlaybackContext.html5Preference"
            )
            .toString(),
            "v1,WEB,true,HTML5_PREF_WANTS"
        )
        XCTAssertEqual(run(c, "sent[0].method + ',' + sent[0].signal").toString(), "POST,s", "init's other fields kept")
        XCTAssertEqual(run(c, "got.status").toInt32(), 200)

        // Not the website's player, or not the player's path: as it came.
        c.evaluateScript("""
        var music = request('WEB_REMIX', 'm'), embed = request('WEB_EMBEDDED_PLAYER', 'e'), next = request('WEB', 'n');
        fetch('https://music.youtube.com/youtubei/v1/player', { method: 'POST', body: music });
        fetch('/youtubei/v1/player', { method: 'POST', body: embed });
        fetch('/youtubei/v1/next', { method: 'POST', body: next });
        fetch('https://example.com/youtubei/v1/player', { method: 'POST', body: next });
        """)
        // (A player request is looked at before it goes, so the others may pass it.)
        XCTAssertEqual(run(c, "sent.length").toInt32(), 5)
        XCTAssertEqual(
            run(
                c,
                "sent.slice(1).map(function (r) { return r.body === music ? 'm' : r.body === embed ? 'e' : r.body === next ? 'n' : '?'; }).sort().join('')"
            )
            .toString(),
            "emnn"
        )
    }

    /// A clip's, a Short's or a preview's own params are kept: the ask's
    /// protobuf fields are appended to them, in the same alphabet.
    func testOwnParamsKeptWithTheAskAppended() {
        let c = askingContext()
        c.evaluateScript("ask(request('WEB', 'clip', '8gEDYWJj'));")
        XCTAssertEqual(run(c, "JSON.parse(sent[0].body).params").toString(), "8gEDYWJjoAEBogYBLg")
        c.evaluateScript("ask(request('WEB', 'p', '8gEBYQ=='));")
        XCTAssertEqual(run(c, "JSON.parse(sent[1].body).params").toString(), "8gEBYaABAaIGAS4=")
        c.evaluateScript("ask(request('MWEB', 'u', '-_8B'));")
        XCTAssertEqual(run(c, "JSON.parse(sent[2].body).params").toString(), "-_8BoAEBogYBLg")
        // Params that aren't base64: the request goes as it came.
        c.evaluateScript("var odd = request('WEB', 'o', '%%%'); ask(odd);")
        XCTAssertEqual(run(c, "sent[3].body === odd").toBool(), true)
    }

    /// Not OK for this video (an age gate, a preview): that request is sent
    /// again as it came and its answer is the page's; the next is asked
    /// again. Nothing is reloaded.
    func testUnplayableAnswerResendsThatRequestAsItCame() {
        let c = askingContext()
        c
            .evaluateScript(
                "answers = [reply(200, 'LOGIN_REQUIRED'), reply(200, 'LOGIN_REQUIRED')]; var gated = request('WEB', 'g'); ask(gated);"
            )
        XCTAssertEqual(run(c, "sent.length").toInt32(), 2)
        XCTAssertEqual(run(c, "JSON.parse(sent[0].body).params").toString(), YouTubeAds.askParams)
        XCTAssertEqual(run(c, "sent[1].body === gated").toBool(), true)
        XCTAssertEqual(run(c, "JSON.parse(got.text_).playabilityStatus.status").toString(), "LOGIN_REQUIRED")
        c.evaluateScript("ask(request('WEB', 'v'));")
        XCTAssertEqual(
            run(c, "JSON.parse(sent[2].body).params").toString(),
            YouTubeAds.askParams,
            "per request, not per page"
        )
        XCTAssertEqual(run(c, "sent.length").toInt32(), 3)
    }

    /// An HTTP 4xx: sent again as it came, and asked the ordinary way from
    /// then on in the page.
    func testClientErrorResendsAndStopsAsking() {
        let c = askingContext()
        c.evaluateScript("answers = [reply(400, 'OK')]; var first = request('WEB', 'x'); ask(first);")
        XCTAssertEqual(run(c, "sent.length").toInt32(), 2)
        XCTAssertEqual(run(c, "sent[1].body === first && got.status === 200").toBool(), true)
        c.evaluateScript("var later = request('WEB', 'y'); ask(later);")
        XCTAssertEqual(run(c, "sent[2].body === later").toBool(), true)
    }

    func testAskingTurnedOffSendsTheRequestAsItCame() {
        let c = askingContext(asks: false)
        c.evaluateScript("var plain = request('WEB', 'v3'); ask(plain);")
        XCTAssertEqual(run(c, "sent[0].body === plain").toBool(), true)
    }

    /// SPA clicks and playlist next-video transitions call /youtubei/v1/get_watch
    /// with a nested playerRequest whose params may be percent-encoded (%3D),
    /// and receive an array/object containing playerResponse.playabilityStatus.
    func testGetWatchRequestRephrasesNestedPlayerRequestAndPercentEncodedParams() {
        let c = askingContext()
        c.evaluateScript("""
        function watchReq(id, params) {
          var pr = {
            videoId: id,
            playbackContext: { contentPlaybackContext: { referer: 'https://www.youtube.com/watch?v=a' } }
          };
          if (params !== undefined) pr.params = params;
          return JSON.stringify({
            context: { client: { clientName: 'WEB', clientVersion: '2.2' } },
            playerRequest: pr,
            watchNextRequest: { videoId: id }
          });
        }
        function watchReply(status, playability) {
          var text = JSON.stringify([{ playerResponse: { responseContext: {}, playabilityStatus: { status: playability } } }]);
          return { status: status, ok: status >= 200 && status < 300, text_: text,
                   clone: function () { var t = this.text_; return { text: function () { return Promise.resolve(t); } }; } };
        }
        answers = [watchReply(200, 'OK')];
        window.fetch('/youtubei/v1/get_watch?prettyPrint=false', { method: 'POST', body: watchReq('gw1', '8gEBYQ%3D%3D') }).then(function (r) { got = r; });
        """)
        XCTAssertEqual(run(c, "sent.length").toInt32(), 1)
        c.evaluateScript("var gw = JSON.parse(sent[0].body);")
        XCTAssertEqual(
            run(c, "gw.playerRequest.params").toString(),
            "8gEBYaABAaIGAS4%3D",
            "percent-encoded params keep their encoding with ask appended"
        )
        XCTAssertEqual(
            run(c, "gw.playerRequest.playbackContext.contentPlaybackContext.referer").toString(),
            "https://www.youtube.com/watch?v=a#reloadxhr"
        )
        XCTAssertEqual(run(c, "gw.watchNextRequest.videoId").toString(), "gw1")
        // Unplayable get_watch response resends the original request untouched.
        c.evaluateScript("""
        answers = [watchReply(200, 'LOGIN_REQUIRED'), watchReply(200, 'LOGIN_REQUIRED')];
        var gated = watchReq('gw2', '8gEDYWJj');
        window.fetch('/youtubei/v1/get_watch?prettyPrint=false', { method: 'POST', body: gated }).then(function (r) { got = r; });
        """)
        XCTAssertEqual(run(c, "sent.length").toInt32(), 3)
        XCTAssertEqual(run(c, "sent[2].body === gated").toBool(), true)
    }

    /// A held playlist video restarts via playVideoAt(idx) so the queue stays
    /// intact; loadVideoById is never called, and ?t= or mismatched indices
    /// are left alone.
    func testHeldPlaylistVideoRestartsWithPlayVideoAtWithoutDroppingQueue() {
        let c = context(host: "www.youtube.com")
        c.evaluateScript("""
        location.pathname = '/watch'; location.search = '?v=p2&list=PL1&index=2';
        function URLSearchParams(q) { var m = {}; String(q).replace(/^\\?/, '').split('&').forEach(function (kv) { var p = kv.split('='); if (p[0]) m[p[0]] = p[1] || ''; }); this.m = m; }
        URLSearchParams.prototype.get = function (k) { return k in this.m ? this.m[k] : null; };
        var timers = [], clock = 1e12;
        Date.now = function () { return clock; };
        function setTimeout(f) { timers.push(f); }
        function tick() { clock += 100; var now = timers; timers = []; now.forEach(function (f) { f(); }); }
        function wait(ms) { for (var i = 0; i < ms / 100; i++) tick(); }
        var loads = [], playedAt = [], shown = 'p2', list = ['p1', 'p2', 'p3'], idx = 1;
        var video = { paused: false, readyState: 0, currentTime: 0, videoWidth: 0 };
        var player = {
          getVideoData: function () { return { video_id: shown }; },
          getPlaylist: function () { return list; },
          getPlaylistIndex: function () { return idx; },
          playVideoAt: function (i) { playedAt.push(i); },
          loadVideoById: function (id) { loads.push(id); },
          querySelector: function () { return video; }
        };
        var document = { getElementById: function (id) { return id === 'movie_player' ? player : null; },
                         addEventListener: function () {} };
        function answer(id) {
          return JSON.stringify({ responseContext: {}, playabilityStatus: { status: 'OK' }, adPlacements: [{ a: 1 }], videoDetails: { videoId: id } });
        }
        """)
        c.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts))
        c.evaluateScript("JSON.parse(answer('p2')); wait(1500);")
        XCTAssertEqual(
            run(c, "playedAt.join(',')").toString(),
            "1",
            "held playlist item restarts with playVideoAt(idx)"
        )
        XCTAssertEqual(run(c, "loads.length").toInt32(), 0, "loadVideoById is never called on a playlist")

        // With ?t= set, playVideoAt would lose the timestamp: skipped.
        c
            .evaluateScript(
                "location.search = '?v=p3&list=PL1&t=30'; shown = 'p3'; idx = 2; JSON.parse(answer('p3')); wait(1500);"
            )
        XCTAssertEqual(run(c, "playedAt.join(',')").toString(), "1")
        XCTAssertEqual(run(c, "loads.length").toInt32(), 0)
    }

    func testRulesBlockAdPathsAndNeverTheVideo() throws {
        let filters = YouTubeAds.rules
            .filter { ($0["action"] as? [String: Any])?["type"] as? String == "block" }
            .compactMap { ($0["trigger"] as? [String: Any])?["url-filter"] as? String }
        let patterns = try filters.map { try NSRegularExpression(pattern: $0) }
        func blocked(_ url: String) -> Bool {
            patterns.contains { $0.firstMatch(in: url, range: NSRange(url.startIndex..., in: url)) != nil }
        }
        for url in [
            "https://www.youtube.com/api/stats/ads?ver=2",
            "https://www.youtube.com/pagead/adview?x",
            "https://www.youtube.com/ptracking?pltype=adhost",
            "https://www.youtube.com/get_midroll_info?ei=1",
            "https://www.youtube.com/youtubei/v1/player/ad_break?key=1",
            "https://www.youtube.com/pcs/activeview?x",
            "https://s.youtube.com/api/stats/qoe?event=streamingstats&adformat=15_2",
            "https://www.google.com/pagead/lvz?x",
            "https://imasdk.googleapis.com/js/sdkloader/ima3.js",
        ] {
            XCTAssertTrue(blocked(url), url)
        }
        for url in [
            "https://rr1---sn-abc.googlevideo.com/videoplayback?expire=1&itag=18",
            "https://www.youtube.com/youtubei/v1/player?key=1",
            "https://www.youtube.com/youtubei/v1/next?key=1",
            "https://www.youtube.com/api/stats/watchtime?x",
            "https://www.youtube.com/api/stats/playback?x",
            "https://s.youtube.com/api/stats/qoe?event=streamingstats&fmt=18",
            "https://www.youtube.com/watch?v=pagead",
            "https://i.ytimg.com/vi/x/hqdefault.jpg",
            "https://example.com/api/stats/ads",
            "https://notyoutube.com/pagead/x",
        ] {
            XCTAssertFalse(blocked(url), url)
        }
    }

    func testSponsoredTilesAreHiddenOnlyOnYouTube() throws {
        let hiding = YouTubeAds.rules
            .filter { ($0["action"] as? [String: Any])?["type"] as? String == "css-display-none" }
        XCTAssertEqual(hiding.count, 1)
        let rule = try XCTUnwrap(hiding.first)
        let sites = try XCTUnwrap((rule["trigger"] as? [String: Any])?["if-domain"] as? [String])
        XCTAssertTrue(sites.contains("*youtube.com"))
        let selector = try XCTUnwrap((rule["action"] as? [String: Any])?["selector"] as? String)
        XCTAssertTrue(selector.contains("ytd-rich-item-renderer:has(> #content > ytd-ad-slot-renderer)"))
        // A regular tile is never hidden by its name alone.
        for part in selector.components(separatedBy: ", ") where part.hasPrefix("ytd-rich-item-renderer") {
            XCTAssertTrue(part.contains(":has("), part)
        }
    }

    func testAdStatusExceptionMatchesYouTubeFramesIncludingEmbeds() throws {
        let rule = try XCTUnwrap(YouTubeAds.rules.first {
            ($0["action"] as? [String: Any])?["type"] as? String == "ignore-previous-rules"
        })
        let trigger = try XCTUnwrap(rule["trigger"] as? [String: Any])
        XCTAssertEqual(trigger["url-filter"] as? String, "^https?://static\\.doubleclick\\.net/instream/ad_status\\.js")
        XCTAssertNil(trigger["if-domain"], "if-domain checks the main frame and misses embedded players (#1752)")
        let framePatterns = try XCTUnwrap(trigger["if-frame-url"] as? [String])
        let regexes = try framePatterns.map { try NSRegularExpression(pattern: $0) }
        func matchesFrame(_ url: String) -> Bool {
            regexes.contains { $0.firstMatch(in: url, range: NSRange(url.startIndex..., in: url)) != nil }
        }
        for url in [
            "https://www.youtube.com/watch?v=iNSki_etMhI",
            "https://youtube.com/watch?v=iNSki_etMhI",
            "https://m.youtube.com/watch?v=iNSki_etMhI",
            "https://www.youtube.com/embed/iNSki_etMhI",
            "https://www.youtube-nocookie.com/embed/iNSki_etMhI",
            "https://youtube-nocookie.com/embed/iNSki_etMhI",
            "https://www.youtube.com:443/embed/iNSki_etMhI",
        ] {
            XCTAssertTrue(matchesFrame(url), url)
        }
        for url in [
            "https://channel.panasonic.com/contents/24168",
            "https://channel.panasonic.com/?url=https://www.youtube.com/embed/iNSki_etMhI",
            "https://notyoutube.com/embed/iNSki_etMhI",
            "https://youtube.com.example.com/embed/iNSki_etMhI",
            "https://youtube-nocookie.com.example.com/embed/iNSki_etMhI",
            "https://youtube.com:x@example.com/embed/iNSki_etMhI",
            "https://www.youtube.com:1@example.com/embed/iNSki_etMhI",
            "https://youtube-nocookie.com:x@example.com/embed/iNSki_etMhI",
            "https://youtube.com.example.com:443/embed/iNSki_etMhI",
            "https://example.com/?.youtube.com/embed/iNSki_etMhI",
            "https://example.com/#.youtube.com/",
            "https://example.com/youtube.com/embed/iNSki_etMhI",
        ] {
            XCTAssertFalse(matchesFrame(url), url)
        }
    }

    func testShieldListWithYouTubeRulesCompilesInWebKit() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ytads-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try XCTUnwrap(WKContentRuleListStore(url: folder))
        let data = try JSONSerialization.data(withJSONObject: YouTubeAds.rules)
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        let list = try await store.compileContentRuleList(forIdentifier: "fixture", encodedContentRuleList: json)
        XCTAssertNotNil(list)
    }

    func testScriptsFollowShieldAndItsPause() {
        let shield = Shield.shared
        let was = shield.enabled
        let paused = shield.isPaused(on: "youtube.com")
        defer {
            shield.enabled = was
            shield.pause("youtube.com", paused)
        }
        shield.enabled = true
        shield.pause("youtube.com", false)
        XCTAssertEqual(YouTubeAds.scripts(for: "youtube.com").count, 2)
        shield.pause("youtube.com", true)
        XCTAssertEqual(YouTubeAds.scripts(for: "youtube.com").count, 0)
        XCTAssertEqual(YouTubeAds.scripts(for: "example.com").count, 2)
        shield.enabled = false
        XCTAssertEqual(YouTubeAds.scripts(for: "example.com").count, 0)
    }
}
