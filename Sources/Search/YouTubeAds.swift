import Foundation
import WebKit

// YouTube's ads, part of Shield.
//
// Shield's rule list can't stop them on its own: YouTube doesn't fetch its
// ads from someone else's server, it announces them in the player's own data
// (the page's ytInitialPlayerResponse, then each /youtubei/v1/player answer)
// and plays them from the same servers as the video. So on YouTube's own
// hosts, and only there, a small script in the page's world takes the ad
// schedule out of that data before the player reads it: the keys
// adPlacements, adSlots, playerAds and adBreakHeartbeatParams, at the top of
// an answer that looks like YouTube's (it has responseContext,
// playabilityStatus, streamingData or videoDetails), or of the playerResponse
// such an answer carries. Nothing else is touched; an answer of any other
// shape is handed on as it came, so a change at YouTube leaves the video
// playing, with its ads, rather than broken.
//
// On a return visit YouTube may answer a watch page whose pre-roll was taken
// out by holding the video at 0:00, 5 to 30 seconds, before it plays. The
// same video started again through the player's own loadVideoById plays at
// once, which is what public filter lists do for this hold. So when the
// first page's data had an ad schedule taken out, on a /watch page (not an
// embed, not a playlist, not YouTube Music), the script starts that video
// again, once, at the page's own `t`, as soon as the player is there. A
// page whose data had no ads is left alone, and so are later videos opened
// inside the page.
//
// That restart alone left holds of 10 to 18 s (#2028): an answer issued
// with a pre-roll has the video stream hold the video back for most of the
// ad's length, and the restart's own answer usually carries one too. So the
// player's request for a video (/youtubei/v1/player, website clients WEB
// and MWEB only) goes out with askParams appended to its own player params
// and a mark on its referer, which YouTube answers with no ad schedule:
// nothing to hold for. The request is otherwise sent as it came (gzip read
// and packed again when the player zipped it). Per request, an answer that
// isn't OK (HTTP or playability) is replaced by the same request sent
// again as it came; an HTTP 4xx also stops asking this way for the page.
// The hidden setting shield.youtubeAsk = false turns it off alone
// (YouTubeAds.asks), and a release can change askParams or flip the default
// without touching the rest. This is the part most likely to need changing
// when YouTube changes. The params value is from a public comment on #2028;
// no filter list's code is used.
//
// Written for Search from YouTube's page structure as it is publicly
// documented; no code is taken from another blocker.
//
// What the page-world script can reach, for Security: only the page's own
// JSON.parse, Response.prototype.json, fetch, XMLHttpRequest's open and
// send (the player's own fetch to YouTube's /youtubei/v1/player and
// /youtubei/v1/get_watch, on YouTube's hosts, changed in two fields and
// sent where it was going; read and packed with the browser's own Request,
// Response, Blob and (De)CompressionStream), navigator.sendBeacon, three
// window properties (ytInitialPlayerResponse, ytInitialData, and ytcfg,
// whose set() it wraps to turn one experiment flag off), all of which the
// page itself can already rewrite, and the player's own loadVideoById and
// playVideoAt, which the page calls itself whenever a video or playlist
// item is opened. It carries no handler, no message, no
// Search name or global, sends nothing anywhere (the requests it answers are
// the ones Shield would have blocked) and runs nothing it is given (no eval,
// no Function). A WKUserScript is injected by WebKit, so a page's CSP doesn't
// apply to it and needs no exception. Its source is visible through
// toString(), as LiveRate's and the passkeys patch are: never hidden.
//
// A second script, in Search's own world (pages can't see it), is the
// fallback when an ad plays all the same: while YouTube's player says
// `ad-showing`, the video is muted, and its sound is put back the moment the
// ad is over. It no longer speeds the ad up: the player times each pre-roll
// and calls one that plays in under 40% of its length a blocker (the n.k_
// check in base.js), which at 16× it always was. It never seeks either: an
// ad stitched into the video itself would make a jump to "the end" the end
// of the video.
//
// YouTube also tests, on every watch page, whether a blocker is there: did
// static.doubleclick.net's ad_status.js run (it sets google_ad_status), did
// the ad id request and the ad reports go through. Shield's list blocks all
// three, and for an account YouTube enforces on, a failed test writes its
// wall ("Ad blockers violate YouTube's Terms of Service") over a player
// answer that said OK (#1320). So the tests are passed where it costs
// nothing: ad_status.js, one line setting a flag, is let through in
// YouTube's own frames (watch pages and embedded players alike); the ad id and ad reports that Shield blocks are answered
// in the page with an empty 200 before they leave, so nothing is sent and
// nothing fails. And an answer that carries the wall dormant
// (auxiliaryUi.messageRenderers.bkaEnforcementMessageViewModel) keeps its
// playabilityStatus and videoDetails when the wall is written over them:
// the wall's fields are signed, so taking it out or changing it gives
// "Something went wrong" instead.
//
// Both go into a tab only while Shield is on and not paused for the site the
// tab is on (Settings' "Block on youtube.com" turns them off there), and each
// does nothing in a frame that isn't one of YouTube's hosts.

enum YouTubeAds {
    /// Where the scripts work. Exact hosts: accounts.youtube.com and the
    /// like are YouTube's but have no player.
    static let hosts = [
        "youtube.com",
        "www.youtube.com",
        "m.youtube.com",
        "music.youtube.com",
        "youtube-nocookie.com",
        "www.youtube-nocookie.com",
    ]

    /// The hosts for this run: test runs can add a local stand-in for
    /// YouTube (`test.youtubeHosts` in the test settings), so a fixture page
    /// can be checked without YouTube.
    static var hostsThisRun: [String] {
        guard Store.testing else {
            return hosts
        }
        return hosts + (Store.settings.stringArray(forKey: "test.youtubeHosts") ?? [])
    }

    /// The scripts for the next document of a tab on `site` (its main
    /// frame's host, without www): none while Shield is off or paused there.
    @MainActor
    static func scripts(for site: String?) -> [WKUserScript] {
        guard Shield.shared.enabled, !Shield.shared.isPaused(on: site) else {
            return []
        }
        let hosts = hostsThisRun
        return [
            Armed.script(page(hosts: hosts), .atDocumentStart, mainFrameOnly: false, in: .page),
            Armed.script(skipper(hosts: hosts), .atDocumentStart, mainFrameOnly: false, in: Web.world),
        ]
    }

    static func hostList(_ hosts: [String]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: hosts)) ?? Data("[]".utf8)
        return String(data: data, encoding: .utf8) ?? "[]"
    }

    /// Whether the player's requests ask for a video with no ad schedule
    /// (#2028, see `ask` in the page script). On unless the hidden setting
    /// `shield.youtubeAsk` says false, so it can be turned off on its own,
    /// leaving the rest of Shield's YouTube handling as it was, should
    /// YouTube start refusing it.
    static var asks: Bool {
        Store.settings.object(forKey: "shield.youtubeAsk") as? Bool ?? true
    }

    /// The player params asked with (protobuf, base64url: field 20 = 1,
    /// field 100 = "."), appended to the request's own, which YouTube
    /// answers with no ad schedule. Value from a public comment on #2028.
    static let askParams = "oAEBogYBLg"

    /// In the page's own world, before any of its scripts.
    static func page(hosts: [String], asks: Bool = YouTubeAds.asks) -> String {
        let askLiteral = asks ? "'\(askParams)'" : "null"
        return """
        (function () {
          'use strict';
          if (\(hostList(hosts)).indexOf(location.hostname) < 0) return;
          // Taken now, before the page runs: what the page puts in their
          // place later is never what this calls.
          var apply = Reflect.apply, owns = Object.prototype.hasOwnProperty,
              define = Object.defineProperty, isArray = Array.isArray,
              rawParse = JSON.parse, rawStringify = JSON.stringify, assign = Object.assign,
              rawAtob = window.atob, rawBtoa = window.btoa,
              rawDecode = window.decodeURIComponent, rawEncode = window.encodeURIComponent;
          var ads = ['adPlacements', 'adSlots', 'playerAds', 'adBreakHeartbeatParams'];
          var marks = ['responseContext', 'playabilityStatus', 'streamingData', 'videoDetails'];
          function plain(o) { return o !== null && typeof o === 'object' && !isArray(o); }
          function youtubes(o) {
            for (var i = 0; i < marks.length; i++) if (apply(owns, o, [marks[i]])) return true;
            return false;
          }
          // Whether it took anything out.
          function strip(o) {
            if (!plain(o) || !youtubes(o)) return false;
            var cut = false;
            for (var i = 0; i < ads.length; i++) if (apply(owns, o, [ads[i]])) { delete o[ads[i]]; cut = true; }
            return cut;
          }
          // The wall, written over an answer that said OK: the answer keeps
          // its status and its video. Any other status is taken as written.
          var wall = 'bkaEnforcementMessageViewModel';
          function walled(v) {
            return plain(v) && plain(v.errorScreen) && apply(owns, v.errorScreen, ['enforcementMessageViewModel']);
          }
          function hold(o) {
            var aux = o.auxiliaryUi, shown = plain(aux) && plain(aux.messageRenderers) && aux.messageRenderers;
            if (!shown || !apply(owns, shown, [wall]) || !apply(owns, o, ['playabilityStatus'])) return;
            var status = o.playabilityStatus, details = o.videoDetails, refused = false;
            define(o, 'playabilityStatus', {
              get: function () { return status; },
              set: function (v) { if (walled(v)) refused = true; else status = v; },
              enumerable: true, configurable: true
            });
            define(o, 'videoDetails', {
              get: function () { return details; },
              set: function (v) { if (v !== undefined || !refused) details = v; },
              enumerable: true, configurable: true
            });
          }
          // The video an answer is for, if it says; never a live one, whose
          // start a reload would move.
          function videoOf(o) {
            var d = plain(o) && o.videoDetails;
            if (!plain(d) || d.isLive === true || d.isLiveContent === true) return null;
            return typeof d.videoId === 'string' ? d.videoId : null;
          }
          function one(o) {
            if (!plain(o)) return;
            var cut = strip(o), id = videoOf(o);
            if (youtubes(o)) hold(o);
            if (apply(owns, o, ['playerResponse']) && plain(o.playerResponse)) {
              if (strip(o.playerResponse)) cut = true;
              id = id || videoOf(o.playerResponse);
              if (youtubes(o.playerResponse)) hold(o.playerResponse);
            }
            if (cut && id) {
              rememberStripped(id);
              later(id);
            }
            return cut;
          }
          // Whatever happens in here, the page gets back what it asked for.
          function prune(value) {
            try {
              if (isArray(value)) {
                for (var i = 0; i < value.length && i < 8; i++) one(value[i]);
              } else {
                one(value);
              }
            } catch (e) {}
            return value;
          }
          try {
            var parse = JSON.parse;
            if (typeof parse === 'function') {
              define(JSON, 'parse', {
                value: ({ parse(text, reviver) { return prune(apply(parse, JSON, arguments)); } }).parse,
                writable: true, enumerable: false, configurable: true
              });
            }
          } catch (e) {}
          try {
            var json = typeof Response === 'function' && Response.prototype.json;
            var then = Promise.prototype.then;
            if (typeof json === 'function') {
              define(Response.prototype, 'json', {
                value: ({ json() { return apply(then, apply(json, this, []), [prune]); } }).json,
                writable: true, enumerable: true, configurable: true
              });
            }
          } catch (e) {}
          // The ad id and the ad reports Shield blocks, answered here with
          // an empty 200 instead of failing: YouTube counts a failure as a
          // blocker. Nothing is sent.
          var tested = \(standInPattern);
          function answered(u) {
            try { return tested.test(String(new URL(u, location.href))); } catch (e) { return false; }
          }
          // The player's own request for a video, asked as one that comes
          // with no ad schedule (#2028). Taking the schedule out of the
          // answer isn't enough: an answer issued with a pre-roll has the
          // video stream hold back the video for most of that ad's length,
          // black with a spinner, whatever the player is told afterwards.
          // So the request for a video on YouTube's website (client WEB or
          // MWEB: never Music, an embed or a TV) goes out with `ask` added
          // to its player params (protobuf fields appended, the request's
          // own kept: a clip's or a preview's still say what they said) and
          // a mark on its referer, and the server answers with no ads to
          // hold for. The video, the account and everything else in the
          // request go as they came. Per request: should YouTube answer it
          // with a status other than OK, the request is sent again as it
          // came and that answer is the one the page gets; an HTTP 4xx does
          // the same and stops asking this way for the page. `ask` is null
          // when it is turned off (shield.youtubeAsk, YouTubeAds.asks).
          var ask = \(askLiteral), askRefused = false;
          function playerRequest(u) {
            try {
              var url = new URL(u, location.href);
              return (url.pathname === '/youtubei/v1/player' || url.pathname === '/youtubei/v1/get_watch')
                && \(hostList(hosts)).indexOf(url.hostname) >= 0;
            } catch (e) { return false; }
          }
          // The request's params with `ask`'s fields appended (in a
          // protobuf the last value of a field wins), in the same alphabet,
          // padding and percent-encoding; null if they can't be read.
          function withAsk(params) {
            if (params === undefined || params === null || params === '') return ask;
            if (typeof params !== 'string' || typeof rawAtob !== 'function' || typeof rawBtoa !== 'function') return null;
            var decoded = params, pct = false;
            if (params.indexOf('%') >= 0) {
              if (typeof rawDecode !== 'function' || typeof rawEncode !== 'function') return null;
              try { decoded = rawDecode(params); } catch (e) { return null; }
              pct = decoded !== params;
            }
            var url = /[-_]/.test(decoded), padded = decoded.indexOf('=') >= 0, text = decoded.replace(/=+$/, '');
            var std = text.replace(/-/g, '+').replace(/_/g, '/');
            while (std.length % 4) std += '=';
            var mine = ask.replace(/-/g, '+').replace(/_/g, '/');
            while (mine.length % 4) mine += '=';
            var joined;
            try { joined = apply(rawBtoa, window, [apply(rawAtob, window, [std]) + apply(rawAtob, window, [mine])]); } catch (e) { return null; }
            if (url) joined = joined.replace(/\\+/g, '-').replace(/\\//g, '_');
            var out = padded ? joined : joined.replace(/=+$/, '');
            return pct ? rawEncode(out) : out;
          }
          // The request's text as it should go, or null to send it as it is.
          // Handles both /youtubei/v1/player (top-level videoId/params) and
          // /youtubei/v1/get_watch (nested under playerRequest).
          function rephrase(text) {
            if (!ask || askRefused || typeof text !== 'string') return null;
            var o;
            try { o = apply(rawParse, JSON, [text]); } catch (e) { return null; }
            if (!plain(o) || !plain(o.context) || !plain(o.context.client)) return null;
            var name = o.context.client.clientName;
            if (name !== 'WEB' && name !== 'MWEB') return null;
            var target = plain(o.playerRequest) ? o.playerRequest : o;
            if (typeof target.videoId !== 'string') return null;
            var params = withAsk(target.params);
            if (params === null) return null;
            target.params = params;
            var playback = target.playbackContext, content = plain(playback) && playback.contentPlaybackContext;
            if (plain(content) && typeof content.referer === 'string' && content.referer.indexOf('#') < 0) content.referer += '#reloadxhr';
            return apply(rawStringify, JSON, [o]);
          }
          // A request whose body may be gzip, as the player sends it: read,
          // rephrased, and packed again the same way. Null: send as it is.
          var RawRequest = window.Request, RawResponse = window.Response, RawBlob = window.Blob;
          var Unzip = window.DecompressionStream, Zip = window.CompressionStream;
          var Encoder = window.TextEncoder, Decoder = window.TextDecoder;
          function bytesOf(input, init) {
            var body = init && init.body;
            if (typeof body === 'string') return Promise.resolve(body);
            if (body instanceof ArrayBuffer || ArrayBuffer.isView(body)) return Promise.resolve(body);
            if (body == null && RawRequest && input instanceof RawRequest && input.method === 'POST') return input.clone().arrayBuffer();
            return null;
          }
          function rephraseBody(body) {
            if (typeof body === 'string') return Promise.resolve(rephrase(body));
            var view = new Uint8Array(ArrayBuffer.isView(body) ? body.buffer.slice(body.byteOffset, body.byteOffset + body.byteLength) : body);
            var zipped = view.length > 2 && view[0] === 0x1f && view[1] === 0x8b;
            if (zipped && !(Unzip && Zip)) return Promise.resolve(null);
            if (!zipped && !(Encoder && Decoder)) return Promise.resolve(null);
            var text = zipped
              ? new RawResponse(new RawBlob([view]).stream().pipeThrough(new Unzip('gzip'))).text()
              : Promise.resolve(new Decoder().decode(view));
            return text.then(function (t) {
              var again = rephrase(t);
              if (again === null) return null;
              if (!zipped) return new Encoder().encode(again);
              return new RawResponse(new RawBlob([again]).stream().pipeThrough(new Zip('gzip'))).arrayBuffer();
            });
          }
          // Whether an answer to an asked request is one to keep: HTTP OK
          // and a playability status of OK (top-level or inside get_watch's
          // playerResponse). Anything unreadable is kept.
          function playabilityOf(o) {
            if (!plain(o)) return null;
            if (plain(o.playabilityStatus) && typeof o.playabilityStatus.status === 'string') return o.playabilityStatus.status;
            if (plain(o.playerResponse) && plain(o.playerResponse.playabilityStatus)
                && typeof o.playerResponse.playabilityStatus.status === 'string') return o.playerResponse.playabilityStatus.status;
            return null;
          }
          function playable(response) {
            if (!response || typeof response.status !== 'number') return Promise.resolve(true);
            if (response.status >= 400 && response.status < 500) { askRefused = true; return Promise.resolve(false); }
            if (!response.ok || typeof response.clone !== 'function') return Promise.resolve(true);
            return response.clone().text().then(function (t) {
              var o = apply(rawParse, JSON, [t]);
              var status = null;
              if (isArray(o)) {
                for (var i = 0; i < o.length && i < 8 && status === null; i++) status = playabilityOf(o[i]);
              } else {
                status = playabilityOf(o);
              }
              return typeof status !== 'string' || status === 'OK';
            }, function () { return true; }).then(null, function () { return true; });
          }
          try {
            var fetch = window.fetch;
            if (typeof fetch === 'function') {
              window.fetch = ({ fetch(input, init) {
                var u = typeof input === 'string' || input instanceof URL ? input : input && input.url;
                if (u && answered(u)) return Promise.resolve(new Response('', { status: 200, statusText: 'OK' }));
                if (u && ask && !askRefused && playerRequest(u)) {
                  var self = this, args = arguments, read = null, original = args;
                  try {
                    // The request as it came, kept whole for a second send.
                    if (RawRequest && input instanceof RawRequest) original = [input.clone()];
                    read = bytesOf(input, init);
                  } catch (e) { read = null; }
                  if (read) {
                    var asIs = function () { return apply(fetch, self, original); };
                    return read.then(rephraseBody).then(function (body) {
                      if (body === null) return asIs();
                      var changed = assign({}, init, { body: body });
                      var sent = RawRequest && input instanceof RawRequest
                        ? apply(fetch, self, [new RawRequest(input, changed)])
                        : apply(fetch, self, [input, changed]);
                      return sent.then(function (response) {
                        return playable(response).then(function (keep) { return keep ? response : asIs(); });
                      });
                    }, asIs);
                  }
                }
                return apply(fetch, this, arguments);
              } }).fetch;
            }
          } catch (e) {}
          try {
            var X = XMLHttpRequest.prototype, open = X.open, send = X.send, asked = new WeakMap();
            X.open = ({ open(method, u) {
              if (answered(u)) asked.set(this, String(new URL(u, location.href))); else asked.delete(this);
              return apply(open, this, arguments);
            } }).open;
            X.send = ({ send() {
              var u = asked.get(this);
              if (!u) return apply(send, this, arguments);
              var request = this;
              define(request, 'readyState', { value: 4 });
              define(request, 'status', { value: 200 });
              define(request, 'statusText', { value: 'OK' });
              define(request, 'responseText', { value: '' });
              define(request, 'response', { value: '' });
              define(request, 'responseURL', { value: u });
              setTimeout(function () {
                request.dispatchEvent(new Event('readystatechange'));
                request.dispatchEvent(new ProgressEvent('load'));
                request.dispatchEvent(new ProgressEvent('loadend'));
              }, 0);
            } }).send;
          } catch (e) {}
          try {
            var beacon = navigator.sendBeacon;
            if (typeof beacon === 'function') {
              navigator.sendBeacon = ({ sendBeacon(u) {
                return answered(u) ? true : apply(beacon, this, arguments);
              } }).sendBeacon;
            }
          } catch (e) {}
          // YouTube's player can be told, by an experiment flag, to count
          // a pre-roll the server streams (SABR) as a blocker when the
          // player's data has no pre-roll in its schedule — which is what
          // taking the schedule out above leaves (b485e332 base.js: the
          // m.p_ check under html5_enable_t1_enf_on_sabr). The flag is
          // turned off where YouTube's own config holds it, so the player
          // skips that check rather than failing it. Nothing else in the
          // config is touched.
          var sabr = 'html5_enable_t1_enf_on_sabr';
          function quiet(d) {
            try {
              var configs = plain(d) && d.WEB_PLAYER_CONTEXT_CONFIGS;
              if (plain(configs)) {
                for (var k in configs) {
                  var c = configs[k];
                  if (plain(c) && typeof c.serializedExperimentFlags === 'string' && c.serializedExperimentFlags.indexOf(sabr + '=true') >= 0)
                    c.serializedExperimentFlags = c.serializedExperimentFlags.split(sabr + '=true').join(sabr + '=false');
                }
              }
              var flags = plain(d) && d.EXPERIMENT_FLAGS;
              if (plain(flags) && flags[sabr] === true) flags[sabr] = false;
            } catch (e) {}
          }
          // The page's `var ytcfg = {d, get, set}` goes through this setter;
          // its set() is wrapped so each value set is looked at once set.
          try {
            if (!apply(owns, window, ['ytcfg'])) {
              var cfg;
              define(window, 'ytcfg', {
                get: function () { return cfg; },
                set: function (value) {
                  cfg = value;
                  try {
                    if (plain(value) && typeof value.set === 'function' && typeof value.d === 'function') {
                      var set = value.set, d = value.d;
                      value.set = ({ set() {
                        var result = apply(set, this, arguments);
                        try { quiet(apply(d, value, [])); } catch (e) {}
                        return result;
                      } }).set;
                    }
                  } catch (e) {}
                },
                enumerable: true, configurable: true
              });
            }
          } catch (e) {}
          // The first page's data is a script's `var ytInitial… = {…}`: a
          // setter already there is what that assignment goes through.
          // Stripped once inside prune() so later(id) and stripped[id] always
          // record it even if ytInitialPlayerResponse arrives after
          // DOMContentLoaded (#2028).
          var cutFirst = false;
          ['ytInitialPlayerResponse', 'ytInitialData'].forEach(function (name) {
            try {
              if (apply(owns, window, [name])) return;
              var held;
              define(window, name, {
                get: function () { return held; },
                set: function (value) {
                  if (name === 'ytInitialPlayerResponse') {
                    try { if (one(value)) cutFirst = true; } catch (e) {}
                    held = value;
                  } else {
                    held = prune(value);
                  }
                },
                enumerable: true, configurable: true
              });
            } catch (e) {}
          });
          // A watch page's video, held at 0:00 for its missing pre-roll,
          // started again by the player itself: once per video, and not
          // again for a minute (when, and which video, it last was).
          var kicked = Object.create(null), watching = Object.create(null);
          var stripped = Object.create(null), strippedOrder = [];
          function rememberStripped(id) {
            if (!stripped[id]) {
              strippedOrder.push(id);
              if (strippedOrder.length > 64) {
                var oldest = strippedOrder.shift();
                if (oldest) delete stripped[oldest];
              }
            }
            stripped[id] = Date.now();
          }
          function kickedLately(id) { return kicked[id] && Date.now() - kicked[id] < 60000; }
          function seconds(t) {
            if (!t) return 0;
            if (/^\\d+$/.test(t)) return +t;
            var m = /^(?:(\\d+)h)?(?:(\\d+)m)?(?:(\\d+)s)?$/.exec(t);
            return m ? (+(m[1] || 0)) * 3600 + (+(m[2] || 0)) * 60 + (+(m[3] || 0)) : 0;
          }
          function videoPlaying(video) {
            return !!(video && !video.paused && video.readyState >= 2 && video.currentTime > 0
                      && (video.videoWidth === undefined || video.videoWidth > 0));
          }
          function currentWatchId() {
            try {
              if (location.pathname !== '/watch') return null;
              return new URLSearchParams(location.search).get('v');
            } catch (e) { return null; }
          }
          function currentShortsId() {
            try {
              if (location.pathname.indexOf('/shorts/') !== 0) return null;
              var m = location.pathname.match(/^\\/shorts\\/([^/?]+)/);
              return m ? m[1] : null;
            } catch (e) { return null; }
          }
          function currentPageVideoId() { return currentWatchId() || currentShortsId(); }
          function playerForPage() {
            if (location.pathname.indexOf('/shorts') === 0) {
              return document.getElementById('shorts-player') || document.getElementById('movie_player');
            }
            return document.getElementById('movie_player');
          }
          // On a playlist, loadVideoById drops the queue; playVideoAt(idx)
          // reloads the same item through /youtubei/v1/get_watch (which gets
          // askParams) while keeping the playlist and its index intact.
          function playlistIndex(player, id) {
            if (!player || typeof player.getPlaylist !== 'function' || typeof player.getPlaylistIndex !== 'function'
                || typeof player.playVideoAt !== 'function') return -1;
            var pl = player.getPlaylist(), idx = player.getPlaylistIndex();
            return isArray(pl) && typeof idx === 'number' && idx >= 0 && pl[idx] === id ? idx : -1;
          }
          try {
            document.addEventListener('DOMContentLoaded', function () {
              try {
                if (location.pathname !== '/watch' || location.hostname.indexOf('music.') === 0) return;
                var query = new URLSearchParams(location.search), id = query.get('v');
                if (!id) return;
                var listed = !!query.get('list');
                var at = seconds(query.get('t') || query.get('start')), href = location.href;
                if (listed && at > 0) return;
                if (!cutFirst && !stripped[id]) return;
                var until = Date.now() + 10000, retried = false, kickAt = 0;
                (function look() {
                  if (location.href !== href || Date.now() > until) return;
                  var player = document.getElementById('movie_player');
                  if (player && (listed ? typeof player.playVideoAt === 'function' : typeof player.loadVideoById === 'function')) {
                    var video = player.querySelector('video');
                    if (videoPlaying(video)) return;
                    var data = typeof player.getVideoData === 'function' ? player.getVideoData() : null;
                    // Wait until the player has bound this video (when it reports one)
                    // so Polymer's own initial setup doesn't immediately overwrite the kick (#2028).
                    if (data && data.video_id && data.video_id !== id) { setTimeout(look, 100); return; }
                    var idx = listed ? playlistIndex(player, id) : -1;
                    if (listed && idx < 0) { setTimeout(look, 100); return; }
                    if (!kickAt) {
                      if (kickedLately(id)) return;
                      kicked[id] = Date.now();
                      kickAt = Date.now();
                      try { if (listed) player.playVideoAt(idx); else player.loadVideoById(id, at); } catch (e) {}
                      setTimeout(look, 100);
                      return;
                    }
                    // If the initial full-load kick was swallowed while the player
                    // was still booting and the video is still black 2.5s later, retry once.
                    // Paused by the person meanwhile: theirs, never restarted.
                    // A video held black stays paused === false (#2051 review).
                    if (video && video.paused && video.currentTime > 0) return;
                    if (!retried && Date.now() - kickAt >= 2500) {
                      retried = true;
                      kicked[id] = Date.now();
                      try { if (listed) player.playVideoAt(idx); else player.loadVideoById(id, at); } catch (e) {}
                      return;
                    }
                    if (retried) return;
                  }
                  setTimeout(look, 100);
                })();
              } catch (e) {}
            }, { once: true });
          } catch (e) {}
          // On in-page navigation to a watch page whose player response was
          // prefetched and stripped earlier (e.g. >15s ago on Home or Related),
          // re-arm later(id) immediately (#2028).
          function checkNav() {
            try {
              var id = currentPageVideoId();
              if (id && stripped[id]) later(id);
            } catch (e) {}
          }
          try { document.addEventListener('yt-navigate-finish', checkNav); } catch (e) {}
          try { window.addEventListener('popstate', checkNav); } catch (e) {}
          // The videos opened inside the page after the first: a video
          // clicked in the results, beside a video or on the home page. The
          // player asks /youtubei/v1/player for it, and its pre-roll taken
          // out of that answer, the stream still holds the video for the
          // ad's length, 5 seconds to well past 20, black with a spinner
          // (idea 1487). Once the page is that video's watch page and the
          // player has it, a video still not playing is started again the
          // same way. Within 15 seconds of the answer, and a video started
          // again isn't for a minute: the player's own second answer for it
          // is left alone.
          function later(id) {
            if (kickedLately(id) || watching[id]) return;
            // Never drop the video the user actually navigated to because
            // prefetched thumbnails filled the watch cap: evict the oldest
            // non-current entry instead (#2028).
            var keys = Object.keys(watching);
            if (keys.length >= 3) {
              var active = currentPageVideoId(), drop = null;
              for (var i = 0; i < keys.length; i++) {
                if (keys[i] !== active) { drop = keys[i]; break; }
              }
              if (!drop) return;
              delete watching[drop];
            }
            var token = {};
            watching[id] = token;
            var until = Date.now() + 15000, since = 0, playingSince = 0;
            (function look() {
              try {
                if (watching[id] !== token) return;
                if (kickedLately(id) || Date.now() > until) { delete watching[id]; return; }
                var query = new URLSearchParams(location.search);
                var onWatch = location.pathname === '/watch' && query.get('v') === id;
                var onShorts = currentShortsId() === id;
                if (!onWatch && !onShorts) { setTimeout(look, 100); return; }
                var player = playerForPage();
                var data = player && typeof player.getVideoData === 'function' ? player.getVideoData() : null;
                if (!player || !data || data.video_id !== id) { setTimeout(look, 100); return; }
                // Shorts have no t, list or playlist index: only a plain
                // loadVideoById on #shorts-player (#2278).
                var listed = false, t = null, idx = -1;
                if (onWatch) {
                  if (location.hostname.indexOf('music.') === 0) { delete watching[id]; return; }
                  listed = !!query.get('list');
                  t = query.get('t') || query.get('start');
                  if (listed) {
                    if (t || typeof player.playVideoAt !== 'function') { delete watching[id]; return; }
                    idx = playlistIndex(player, id);
                    if (idx < 0) { setTimeout(look, 100); return; }
                  }
                }
                if (!listed && typeof player.loadVideoById !== 'function') {
                  delete watching[id]; return;
                }
                var video = player.querySelector('video');
                // Playing this video: require sustained playback (~300ms) so a
                // reused <video> transiently holding the previous video's
                // currentTime/readyState on a related click never aborts the watch (#2028).
                if (videoPlaying(video)) {
                  if (!playingSince) playingSince = Date.now();
                  if (Date.now() - playingSince >= 300) { delete watching[id]; return; }
                  setTimeout(look, 100);
                  return;
                }
                // Played, then paused by the person: nothing held, and
                // never started again from under them (#2051 review).
                // Only on the way out of playing: reset every look, since
                // would never reach its second.
                if (playingSince) {
                  if (video && video.paused) { delete watching[id]; return; }
                  playingSince = 0;
                  since = 0;
                }
                // A video starts within a second of the player having it;
                // one held stays black for 5 or more. Only one still not
                // playing a second after the player has it is started again, at
                // the page's own t if it has one, else where YouTube
                // would start it.
                if (!since) since = Date.now();
                if (Date.now() - since >= 1000) {
                  delete watching[id];
                  kicked[id] = Date.now();
                  if (listed) player.playVideoAt(idx);
                  else if (t) player.loadVideoById(id, seconds(t));
                  else player.loadVideoById({ videoId: id });
                  return;
                }
              } catch (e) {}
              setTimeout(look, 100);
            })();
          }
        })();
        """
    }

    /// In Search's world: an ad that plays all the same goes by muted, at
    /// its own speed, and the video's sound comes back as it was.
    static func skipper(hosts: [String]) -> String {
        """
        (function () {
          'use strict';
          if (\(hostList(hosts)).indexOf(location.hostname) < 0) return;
          var held = new WeakMap();
          function look(event) {
            var video = event.target;
            if (!(video instanceof HTMLVideoElement)) return;
            var player = video.closest('.html5-video-player');
            var ad = !!player && player.classList.contains('ad-showing');
            var was = held.get(video);
            try {
              if (ad) {
                if (!was) {
                  held.set(video, { muted: video.muted });
                  video.muted = true;
                }
              } else if (was) {
                held.delete(video);
                video.muted = was.muted;
              }
            } catch (e) {}
          }
          ['playing', 'timeupdate', 'durationchange', 'emptied'].forEach(function (type) {
            document.addEventListener(type, look, true);
          });
        })();
        """
    }

    /// Shield's rules for YouTube: where its player reports ads and fetches
    /// them, never the video. Each path is anchored on YouTube's own hosts;
    /// Google's ad hosts that are third parties on YouTube are already in
    /// Shield's list (doubleclick.net, googlesyndication.com…).
    static let paths = [
        "/api/stats/ads",
        "/pagead/",
        "/ptracking",
        "/get_midroll_info",
        "/youtubei/v1/player/ad_break",
        "/pcs/activeview",
    ]

    /// The requests the page script answers itself: Google's ad id, and
    /// the ad reports among `paths` and the qoe rule below. Only what Shield
    /// blocks anyway; the video's own reports go out as before.
    static let standInPattern = #"/^https?:\/\/(?:googleads\.g\.doubleclick\.net\/pagead\/id|(?:[^\/]+\.)?youtube\.com(?:\/api\/stats\/ads|\/pagead\/|\/ptracking|\/api\/stats\/qoe\?.*adformat=))/"#

    /// The ads YouTube puts in its own pages rather than in the player:
    /// the home grid's sponsored tiles, the masthead banner, the promoted
    /// cards in search results and beside a video (#1460). Each is a
    /// custom element YouTube only uses for an ad, matched by name, so a
    /// regular video tile never is. A sponsored tile is a normal grid cell
    /// (ytd-rich-item-renderer) holding an ad slot: the cell is hidden with
    /// it, so the grid closes up instead of keeping an empty hole. A
    /// section is hidden only for the banner it holds as its own content.
    /// The same names EasyList and uBlock Origin hide on youtube.com.
    static let tiles = [
        "ytd-rich-item-renderer:has(> #content > ytd-ad-slot-renderer)",
        "ytd-rich-item-renderer:has(ytd-ad-slot-renderer)",
        "ytd-rich-section-renderer:has(> #content > ytd-statement-banner-renderer)",
        "ytd-ad-slot-renderer",
        "ytd-in-feed-ad-layout-renderer",
        "ytd-display-ad-renderer",
        "ytd-promoted-sparkles-web-renderer",
        "ytd-promoted-video-renderer",
        "ytd-compact-promoted-video-renderer",
        "ytd-search-pyv-renderer",
        "ytd-banner-promo-renderer",
        "ytd-statement-banner-renderer",
        "ytd-video-masthead-ad-v3-renderer",
        "#masthead-ad",
        "ytd-companion-slot-renderer",
        "ytd-action-companion-ad-renderer",
        "ytd-player-legacy-desktop-watch-ads-renderer",
        // m.youtube.com's names for the same.
        "ytm-rich-item-renderer:has(> ad-slot-renderer)",
        "ad-slot-renderer",
        "ytm-promoted-sparkles-web-renderer",
        "ytm-companion-ad-renderer",
    ]

    /// Where the tiles are hidden: YouTube's sites, and in test runs the
    /// local stand-ins (`test.youtubeHosts`).
    static var sites: [String] {
        let extra = Store.testing ? (Store.settings.stringArray(forKey: "test.youtubeHosts") ?? []) : []
        return ["*youtube.com"] + extra.map { "*" + $0 }
    }

    static func filter(path: String) -> String {
        "^https?://([^/]+\\.)?youtube\\.com" + path.replacingOccurrences(of: ".", with: "\\.")
    }

    static var rules: [[String: Any]] {
        var rules: [[String: Any]] = paths.map { path in
            ["trigger": ["url-filter": filter(path: path)], "action": ["type": "block"]]
        }
        // The player's quality reports for an ad, never the video's own.
        rules.append([
            "trigger": ["url-filter": "^https?://([^/]+\\.)?youtube\\.com/api/stats/qoe\\?.*adformat="],
            "action": ["type": "block"],
        ])
        // Google's own ad paths and the video ads SDK, only from YouTube's
        // pages: other sites' players may need the SDK to play at all.
        let youtube = ["*youtube.com", "*youtube-nocookie.com"]
        for filter in ["^https?://([^/]+\\.)?google\\.com/pagead/", "^https?://imasdk\\.googleapis\\.com/"] {
            rules.append([
                "trigger": ["url-filter": filter, "if-domain": youtube],
                "action": ["type": "block"],
            ])
        }
        // YouTube's own blocker test, a one-line script that sets
        // google_ad_status: let through in YouTube's own frames, including
        // embedded players on third-party sites (if-domain only checks the
        // main frame's host, #1752).
        // The host alone: no user name or password before it
        // (https://youtube.com:x@other.example/), and only a port after it.
        let youtubeFrames = [
            "^https?://([^/:@?#]+\\.)?youtube\\.com(:[0-9]+)?/",
            "^https?://([^/:@?#]+\\.)?youtube-nocookie\\.com(:[0-9]+)?/",
        ]
        rules.append([
            "trigger": [
                "url-filter": "^https?://static\\.doubleclick\\.net/instream/ad_status\\.js",
                "if-frame-url": youtubeFrames,
            ],
            "action": ["type": "ignore-previous-rules"],
        ])
        // The sponsored tiles and banners in YouTube's own pages.
        rules.append([
            "trigger": ["url-filter": ".*", "if-domain": sites],
            "action": ["type": "css-display-none", "selector": tiles.joined(separator: ", ")],
        ])
        return rules
    }
}

// YouTube's settings menu (quality, speed, subtitles) scrolled to its end
// handed the rest of the wheel to the page, which scrolled away under the
// player (idea 1492). That is the web's scroll chaining, the same in plain
// WebKit, Safari and Chrome: YouTube's scrolling panel (.ytp-panel,
// overflow-y: auto) doesn't say overscroll-behavior: contain. Search says it
// for that panel alone, on YouTube's own hosts, Shield on or off: the menu
// scrolls as it did and stops at its end. Nothing else on the page changes —
// overscroll-behavior on html or body is what once stopped wheel scrolling
// in WebKit (see Swipe.calm), and this is on neither. Put as Hide Elements'
// sheets are, adopted by the document, so YouTube's style-src can't refuse it.
enum YouTubeMenus {
    static let css = ".ytp-settings-menu .ytp-panel, .ytp-settings-menu .ytp-panel-menu { overscroll-behavior: contain; }"

    @MainActor static var script: String {
        """
        (function () {
          if (\(YouTubeAds.hostList(YouTubeAds.hostsThisRun)).indexOf(location.hostname) < 0) return;
          \(Veiling.sheets)
          window.__officeSheet('office-youtube-menus', '\(css)');
        })();
        """
    }
}

// YouTube's Shorts menu shows the watch-page Ambient mode choice, but the
// Shorts player reads its own flags in PREF and can default to on. Seed those
// flags from an explicit watch-page choice until Shorts has a choice of its own.
// Written in the cookie store, not by the page: WebKit caps a cookie set from
// script at 7 days, and PREF holds every other logged-out YouTube setting too.
final class YouTubeAmbient: NSObject, WKScriptMessageHandler {
    static let name = "searchYouTubeAmbient"
    static let shared = YouTubeAmbient()

    /// Tells Search the PREF values the page sees, on load and on each navigation.
    @MainActor static var script: String {
        """
        (function () {
          const host = location.hostname;
          if (\(YouTubeAds.hostList(YouTubeAds.hostsThisRun)).indexOf(host) < 0) return;
          if (host === 'youtube-nocookie.com' || host.endsWith('.youtube-nocookie.com')) return;

          function syncChoice() {
            const prefs = [...document.cookie.matchAll(/(?:^|;\\s*)PREF=([^;]*)/g)].map(match => match[1]);
            if (prefs.length) window.webkit.messageHandlers.\(name).postMessage(prefs);
          }

          syncChoice();
          document.addEventListener('yt-navigate-start', syncChoice, true);
        })();
        """
    }

    /// PREF's value with the Shorts flags seeded from the watch-page choice,
    /// or nil when there is no watch-page choice or Shorts has one already.
    static func withShortsChoice(_ pref: String) -> String? {
        var keys = pref.components(separatedBy: "&")
        guard let index = keys.firstIndex(where: { $0.hasPrefix("f7=") }) else {
            return nil
        }
        let hex = keys[index].dropFirst(3)
        guard hex.allSatisfy(\.isHexDigit), let flags = UInt32(hex, radix: 16) else {
            return nil
        }
        let watchOn: UInt32 = 0x10, watchChosen: UInt32 = 0x40
        let shortsOn: UInt32 = 0x8000, shortsChosen: UInt32 = 0x10000
        guard flags & watchChosen != 0, flags & shortsChosen == 0 else {
            return nil
        }
        let updated = (flags & ~shortsOn) | shortsChosen | (flags & watchOn != 0 ? shortsOn : 0)
        keys[index] = "f7=" + String(updated, radix: 16)
        return keys.joined(separator: "&")
    }

    /// The PREF to store for a page on `host`, or nil for none: the domain
    /// cookie over a host-only one, with only f7 changed and the rest kept.
    static func update(_ cookies: [HTTPCookie], host: String) -> HTTPCookie? {
        let prefs = cookies.filter { cookie in
            let domain = cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain
            return cookie.name == "PREF" && (host == domain || host.hasSuffix("." + domain))
        }
        guard let pref = prefs.first(where: { $0.domain.hasPrefix(".") }) ?? prefs.first,
              let value = withShortsChoice(pref.value),
              var properties = pref.properties else {
            return nil
        }
        properties[.value] = value
        return HTTPCookie(properties: properties)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let values = message.body as? [String], values.contains(where: { Self.withShortsChoice($0) != nil })
        else {
            return
        }
        MainActor.assumeIsolated {
            let host = message.frameInfo.securityOrigin.host
            // youtube-nocookie.com keeps no preferences: the page script
            // skips it, and so does this, should a message come from it.
            guard message.frameInfo.isMainFrame,
                  YouTubeAds.hostsThisRun.contains(host),
                  !host.hasSuffix("youtube-nocookie.com"),
                  let jar = message.webView?.configuration.websiteDataStore.httpCookieStore else {
                return
            }
            Task { @MainActor in
                if let pref = Self.update(await jar.allCookies(), host: host) {
                    await jar.setCookie(pref)
                }
            }
        }
    }
}
