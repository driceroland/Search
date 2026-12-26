// Generated from Tests/SearchTests/YouTubeAdsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class YouTubeAdsTests
{
    private readonly string answer = "{\"responseContext\":{},\"playabilityStatus\":{\"status\":\"OK\"},\n \"streamingData\":{\"formats\":[{\"itag\":18}]},\"videoDetails\":{\"videoId\":\"x\"},\n \"adPlacements\":[{\"a\":1}],\"playerAds\":[{\"b\":2}],\"adSlots\":[{\"c\":3}],\"adBreakHeartbeatParams\":\"h\",\n \"captions\":{\"k\":1}}";

    [global::Xunit.Fact]
    public void testInlineInitialPlayerResponseGoesThroughTheSetter()
    {
        var c = context(host: "www.youtube-nocookie.com");
        c.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts));
        c.evaluateScript($"var ytInitialPlayerResponse = {(answer)};");
        ((Action)(() => { var __swiftActual1 = run(c, "'adPlacements' in ytInitialPlayerResponse").toBool(); var __swiftExpected1 = false; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = run(c, "window.ytInitialPlayerResponse.streamingData.formats.length").toInt32(); var __swiftExpected2 = 1; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }

    [global::Xunit.Fact]
    public void testOtherShapesAndOtherSitesAreUntouched()
    {
        var c = context(host: "www.youtube.com");
        c.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts));
        ((Action)(() => { var __swiftActual3 = run(c, "JSON.parse('{\"adSlots\":[1],\"x\":1}').adSlots.length").toInt32(); var __swiftExpected3 = 1; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = run(c, "JSON.parse('[1,2]').length").toInt32(); var __swiftExpected4 = 2; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = run(c, "JSON.parse('\"s\"')").toString(); var __swiftExpected5 = "s"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        ((Action)(() => { var __swiftActual6 = run(c, "JSON.parse('{\"a\":2}', function (k, v) { return k === 'a' ? v * 2 : v; }).a").toInt32(); var __swiftExpected6 = 4; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        var threw = run(c, "try { JSON.parse('{'); false } catch (e) { e instanceof SyntaxError }").toBool();
        global::Xunit.Assert.True(threw);
        ((Action)(() => { var __swiftActual7 = run(c, "JSON.parse.name + JSON.parse.length").toString(); var __swiftExpected7 = "parse2"; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
        threw = run(c, "try { new JSON.parse('1'); false } catch (e) { e instanceof TypeError }").toBool();
        global::Xunit.Assert.True(threw);
        var other = context(host: "example.com");
        other.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts));
        ((Action)(() => { var __swiftActual8 = run(other, "JSON.parse === nativeParse").toBool(); var __swiftExpected8 = true; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
        ((Action)(() => { var __swiftActual9 = run(other, "Object.getOwnPropertyDescriptor(window, 'ytInitialPlayerResponse') === undefined").toBool(); var __swiftExpected9 = true; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
        var lookalike = context(host: "accounts.youtube.com");
        lookalike.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts));
        ((Action)(() => { var __swiftActual10 = run(lookalike, "JSON.parse === nativeParse").toBool(); var __swiftExpected10 = true; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
    }

    [global::Xunit.Fact]
    public void testShortsOpenedInsideThePageIsStartedAgainOnce()
    {
        var c = context(host: "www.youtube.com");
        c.evaluateScript("location.pathname = '/shorts/first'; location.search = '';\nfunction URLSearchParams(q) { var m = {}; String(q).replace(/^\\?/, '').split('&').forEach(function (kv) { var p = kv.split('='); if (p[0]) m[p[0]] = p[1] || ''; }); this.m = m; }\nURLSearchParams.prototype.get = function (k) { return k in this.m ? this.m[k] : null; };\nvar timers = [], clock = 1e12;\nDate.now = function () { return clock; };\nfunction setTimeout(f) { timers.push(f); }\nfunction tick() { clock += 100; var now = timers; timers = []; now.forEach(function (f) { f(); }); }\nfunction wait(ms) { for (var i = 0; i < ms / 100; i++) tick(); }\nvar loads = [];\nvar video = { paused: false, readyState: 0, currentTime: 0 };\nvar shown = null;\nvar player = {\n  getVideoData: function () { return { video_id: shown }; },\n  loadVideoById: function (a) { loads.push(typeof a === 'object' ? 'obj:' + a.videoId : a); },\n  querySelector: function () { return video; }\n};\nvar document = {\n  getElementById: function (id) { return id === 'shorts-player' || id === 'movie_player' ? player : null; },\n  addEventListener: function () {}\n};\nfunction answer(id, ads) {\n  var a = { responseContext: {}, playabilityStatus: { status: 'OK' }, videoDetails: { videoId: id } };\n  if (ads) a.adPlacements = [{ a: 1 }];\n  return JSON.stringify(a);\n}");
        c.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts));
        c.evaluateScript("new Response(answer('next', true)).json(); tick();");
        ((Action)(() => { var __swiftActual12 = run(c, "loads.length").toInt32(); var __swiftExpected12 = 0; global::Xunit.Assert.Equal(__swiftExpected12, __swiftActual12); }))();
        c.evaluateScript("location.pathname = '/shorts/next'; shown = 'next'; wait(700);");
        ((Action)(() => { var __swiftActual13 = run(c, "loads.length").toInt32(); var __swiftExpected13 = 0; global::Xunit.Assert.Equal(__swiftExpected13, __swiftActual13); }))();
        c.evaluateScript("wait(400);");
        ((Action)(() => { var __swiftActual14 = run(c, "loads.join()").toString(); var __swiftExpected14 = "obj:next"; global::Xunit.Assert.Equal(__swiftExpected14, __swiftActual14); }))();
        c.evaluateScript("location.pathname = '/shorts/live'; shown = 'live'; loads = []; video = { paused: false, readyState: 4, currentTime: 2 }; JSON.parse(answer('live', true)); wait(3000);");
        ((Action)(() => { var __swiftActual15 = run(c, "loads.length").toInt32(); var __swiftExpected15 = 0; global::Xunit.Assert.Equal(__swiftExpected15, __swiftActual15); }))();
    }

    [global::Xunit.Fact]
    public void testSabrEnforcementFlagIsTurnedOffInYouTubesConfig()
    {
        var c = context(host: "www.youtube.com");
        c.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts));
        c.evaluateScript("var ytcfg={d:function(){return window.yt&&yt.config_||ytcfg.data_||(ytcfg.data_={})},get:function(k,o){return k in ytcfg.d()?ytcfg.d()[k]:o},set:function(){var a=arguments;if(a.length>1)ytcfg.d()[a[0]]=a[1];else{var k;for(k in a[0])ytcfg.d()[k]=a[0][k]}}};\nwindow.ytcfg.set('EMERGENCY_BASE_URL', '/error_204');\nytcfg.set({\"WEB_PLAYER_CONTEXT_CONFIGS\":{\"WEB_PLAYER_CONTEXT_CONFIG_ID_KEVLAR_WATCH\":{\"serializedExperimentFlags\":\"a=true&html5_enable_t1_enf_on_sabr=true&b=1\",\"jsUrl\":\"/s/player/x/base.js\"}},\"EXPERIMENT_FLAGS\":{\"html5_enable_t1_enf_on_sabr\":true,\"kept\":true}});");
        var flags = run(c, "ytcfg.get('WEB_PLAYER_CONTEXT_CONFIGS').WEB_PLAYER_CONTEXT_CONFIG_ID_KEVLAR_WATCH.serializedExperimentFlags").toString();
        ((Action)(() => { var __swiftActual16 = flags; var __swiftExpected16 = "a=true&html5_enable_t1_enf_on_sabr=false&b=1"; global::Xunit.Assert.Equal(__swiftExpected16, __swiftActual16); }))();
        ((Action)(() => { var __swiftActual17 = run(c, "ytcfg.get('EXPERIMENT_FLAGS').html5_enable_t1_enf_on_sabr").toBool(); var __swiftExpected17 = false; global::Xunit.Assert.Equal(__swiftExpected17, __swiftActual17); }))();
        ((Action)(() => { var __swiftActual18 = run(c, "ytcfg.get('EXPERIMENT_FLAGS').kept").toBool(); var __swiftExpected18 = true; global::Xunit.Assert.Equal(__swiftExpected18, __swiftActual18); }))();
        ((Action)(() => { var __swiftActual19 = run(c, "ytcfg.get('EMERGENCY_BASE_URL')").toString(); var __swiftExpected19 = "/error_204"; global::Xunit.Assert.Equal(__swiftExpected19, __swiftActual19); }))();
        ((Action)(() => { var __swiftActual20 = run(c, "ytcfg.get('WEB_PLAYER_CONTEXT_CONFIGS').WEB_PLAYER_CONTEXT_CONFIG_ID_KEVLAR_WATCH.jsUrl").toString(); var __swiftExpected20 = "/s/player/x/base.js"; global::Xunit.Assert.Equal(__swiftExpected20, __swiftActual20); }))();
        ((Action)(() => { var __swiftActual21 = run(c, "ytcfg.get('missing', 7)").toInt32(); var __swiftExpected21 = 7; global::Xunit.Assert.Equal(__swiftExpected21, __swiftActual21); }))();
        var other = context(host: "example.com");
        other.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts));
        ((Action)(() => { var __swiftActual22 = run(other, "Object.getOwnPropertyDescriptor(window, 'ytcfg') === undefined").toBool(); var __swiftExpected22 = true; global::Xunit.Assert.Equal(__swiftExpected22, __swiftActual22); }))();
    }

    private JSContext askingContext(bool asks = true)
    {
        var c = context(host: "www.youtube.com");
        c.evaluateScript("function URL(u, base) {\n  var s = String(u), at = s.indexOf('://');\n  if (at < 0) { this.hostname = String(base).split('/')[2]; this.pathname = s.split('?')[0]; return; }\n  var rest = s.slice(at + 3), slash = rest.indexOf('/');\n  this.hostname = slash < 0 ? rest : rest.slice(0, slash);\n  this.pathname = slash < 0 ? '/' : rest.slice(slash).split('?')[0];\n}\nvar B = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';\nwindow.btoa = function (s) {\n  var out = '';\n  for (var i = 0; i < s.length; i += 3) {\n    var a = s.charCodeAt(i), b = s.charCodeAt(i + 1), c = s.charCodeAt(i + 2);\n    out += B[a >> 2] + B[((a & 3) << 4) | (isNaN(b) ? 0 : b >> 4)]\n      + (isNaN(b) ? '=' : B[((b & 15) << 2) | (isNaN(c) ? 0 : c >> 6)]) + (isNaN(c) ? '=' : B[c & 63]);\n  }\n  return out;\n};\nwindow.atob = function (s) {\n  var out = '', bits = 0, n = 0;\n  for (var i = 0; i < s.length && s[i] !== '='; i++) {\n    var v = B.indexOf(s[i]); if (v < 0) throw new Error('bad');\n    bits = (bits << 6) | v; n += 6;\n    if (n >= 8) { n -= 8; out += String.fromCharCode((bits >> n) & 255); }\n  }\n  return out;\n};\nlocation.href = 'https://www.youtube.com/watch?v=a';\nvar sent = [], answers = [];\nfunction reply(status, playability) {\n  var text = JSON.stringify({ responseContext: {}, playabilityStatus: { status: playability } });\n  return { status: status, ok: status >= 200 && status < 300, text_: text,\n           clone: function () { var t = this.text_; return { text: function () { return Promise.resolve(t); } }; } };\n}\nwindow.fetch = function (input, init) {\n  sent.push({ url: input, body: init && init.body, method: init && init.method, signal: init && init.signal });\n  return Promise.resolve(answers.length ? answers.shift() : reply(200, 'OK'));\n};\nvar got;\nfunction ask(body) { got = undefined; window.fetch('/youtubei/v1/player?prettyPrint=false', { method: 'POST', body: body, signal: 's' }).then(function (r) { got = r; }); }\nfunction request(client, id, params) {\n  var o = { context: { client: { clientName: client, clientVersion: '2.2' }, user: { lockedSafetyMode: false } },\n    videoId: id, racyCheckOk: true,\n    playbackContext: { contentPlaybackContext: { referer: 'https://www.youtube.com/watch?v=a', html5Preference: 'HTML5_PREF_WANTS' } } };\n  if (params !== undefined) o.params = params;\n  return JSON.stringify(o);\n}");
        c.evaluateScript(YouTubeAds.page(hosts: YouTubeAds.hosts, asks: asks));
        return c;
    }

    [global::Xunit.Fact]
    public void testOwnParamsKeptWithTheAskAppended()
    {
        var c = askingContext();
        c.evaluateScript("ask(request('WEB', 'clip', '8gEDYWJj'));");
        ((Action)(() => { var __swiftActual27 = run(c, "JSON.parse(sent[0].body).params").toString(); var __swiftExpected27 = "8gEDYWJjoAEBogYBLg"; global::Xunit.Assert.Equal(__swiftExpected27, __swiftActual27); }))();
        c.evaluateScript("ask(request('WEB', 'p', '8gEBYQ=='));");
        ((Action)(() => { var __swiftActual28 = run(c, "JSON.parse(sent[1].body).params").toString(); var __swiftExpected28 = "8gEBYaABAaIGAS4="; global::Xunit.Assert.Equal(__swiftExpected28, __swiftActual28); }))();
        c.evaluateScript("ask(request('MWEB', 'u', '-_8B'));");
        ((Action)(() => { var __swiftActual29 = run(c, "JSON.parse(sent[2].body).params").toString(); var __swiftExpected29 = "-_8BoAEBogYBLg"; global::Xunit.Assert.Equal(__swiftExpected29, __swiftActual29); }))();
        c.evaluateScript("var odd = request('WEB', 'o', '%%%'); ask(odd);");
        ((Action)(() => { var __swiftActual30 = run(c, "sent[3].body === odd").toBool(); var __swiftExpected30 = true; global::Xunit.Assert.Equal(__swiftExpected30, __swiftActual30); }))();
    }

    [global::Xunit.Fact]
    public void testClientErrorResendsAndStopsAsking()
    {
        var c = askingContext();
        c.evaluateScript("answers = [reply(400, 'OK')]; var first = request('WEB', 'x'); ask(first);");
        ((Action)(() => { var __swiftActual35 = run(c, "sent.length").toInt32(); var __swiftExpected35 = 2; global::Xunit.Assert.Equal(__swiftExpected35, __swiftActual35); }))();
        ((Action)(() => { var __swiftActual36 = run(c, "sent[1].body === first && got.status === 200").toBool(); var __swiftExpected36 = true; global::Xunit.Assert.Equal(__swiftExpected36, __swiftActual36); }))();
        c.evaluateScript("var later = request('WEB', 'y'); ask(later);");
        ((Action)(() => { var __swiftActual37 = run(c, "sent[2].body === later").toBool(); var __swiftExpected37 = true; global::Xunit.Assert.Equal(__swiftExpected37, __swiftActual37); }))();
    }

    [global::Xunit.Fact]
    public void testAskingTurnedOffSendsTheRequestAsItCame()
    {
        var c = askingContext(asks: false);
        c.evaluateScript("var plain = request('WEB', 'v3'); ask(plain);");
        ((Action)(() => { var __swiftActual38 = run(c, "sent[0].body === plain").toBool(); var __swiftExpected38 = true; global::Xunit.Assert.Equal(__swiftExpected38, __swiftActual38); }))();
    }

    [global::Xunit.Fact]
    public void testScriptsFollowShieldAndItsPause()
    {
        var shield = Shield.shared;
        var was = shield.enabled;
        var paused = shield.isPaused(on: "youtube.com");
        try
        {
            shield.enabled = true;
            shield.pause("youtube.com", false);
            ((Action)(() => { var __swiftActual42 = YouTubeAds.scripts(@for: "youtube.com").count; var __swiftExpected42 = 2; global::Xunit.Assert.Equal(__swiftExpected42, __swiftActual42); }))();
            shield.pause("youtube.com", true);
            ((Action)(() => { var __swiftActual43 = YouTubeAds.scripts(@for: "youtube.com").count; var __swiftExpected43 = 0; global::Xunit.Assert.Equal(__swiftExpected43, __swiftActual43); }))();
            ((Action)(() => { var __swiftActual44 = YouTubeAds.scripts(@for: "example.com").count; var __swiftExpected44 = 2; global::Xunit.Assert.Equal(__swiftExpected44, __swiftActual44); }))();
            shield.enabled = false;
            ((Action)(() => { var __swiftActual45 = YouTubeAds.scripts(@for: "example.com").count; var __swiftExpected45 = 0; global::Xunit.Assert.Equal(__swiftExpected45, __swiftActual45); }))();
        }
        finally
        {
            shield.enabled = was;
            shield.pause("youtube.com", paused);
        }
    }
}
