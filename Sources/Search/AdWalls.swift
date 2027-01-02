import Foundation
import WebKit

// Ad-blocker walls, part of Shield.
//
// Some sites test whether their ads got through and, when Shield stopped
// them, put a wall over the page or send it elsewhere. Blocking the test
// itself is what a wall is waiting for, so on the few sites listed here, and
// only while Shield is on and not paused for the site, a small script in the
// page's world makes the test come out as it would without a blocker, while
// the ads stay blocked:
//
// - a request the site sends to an ad server only to see whether it fails is
//   answered in the page with an empty 200 before it leaves; nothing is sent
//   (YouTubeAds answers YouTube's own tests the same way);
// - `googletag` gets the `getVersion` a loaded gpt.js would give it, and
//   `adsbygoogle` exists, as an empty queue, the way the scripts Shield
//   blocks would have left them. Nothing in either runs an ad: the page's
//   own calls go nowhere, as they already do with the scripts blocked.
//
// What each site tests, read from its own scripts (29 Nov 2026):
//
// youmath.it — /9bs8cb32q1691a61.js sends three GETs, to casalemedia.com's
//   and rubiconproject.com's bidding endpoints, and when all three fail it
//   goes to its "[Tecnico] A proposito degli adblocker" page. Its ad engine
//   (heymatic's, bundled) also checks googletag and adsbygoogle below.
// chimica-online.it — heymatic's hey_ngine.js, once consent is given, adds
//   gpt.js and adsbygoogle.js and, if gpt.js's tag is there but
//   googletag.getVersion isn't a function, or adsbygoogle.js's tag is there
//   but adsbygoogle is undefined, replaces the page with "Sembra che tu stia
//   usando un adblocker".
// eltiempo.com — Piano's test (2 Jan 2027): npttech.com/advertising.js, which
//   Shield lets through, adds an empty box with ad class names and, as the
//   slots Shield hides hide it, writes the cookie __adblocker=true, which
//   Piano reads before it covers an article with "Notamos que tu navegador
//   bloquea los anuncios". The script makes its checker, blockAdBlock, only
//   if there is none yet: it finds one whose every check says no blocker.
//
// Written for Search from what these pages do; no code is taken from
// another blocker. Like YouTubeAds' page script, it carries no handler, no
// message and no Search name, sends nothing and runs nothing it is given.

enum AdWalls {
    struct Site {
        /// Registrable names; their subdomains are covered too.
        let hosts: [String]
        /// Requests answered with an empty 200 in the page: whole-URL
        /// prefixes, so nothing but the test itself is answered.
        let answered: [String]
        /// googletag.getVersion and adsbygoogle, as the blocked scripts
        /// would have left them.
        let google: Bool
        /// Piano's blockAdBlock, finding no blocker.
        var piano = false
    }

    static let sites: [Site] = [
        Site(hosts: ["youmath.it"],
             answered: [
                 "https://htlb.casalemedia.com/openrtb/pbjs",
                 "https://fastlane.rubiconproject.com/a/api/fastlane.json",
                 "https://eus.rubiconproject.com/usync.html",
             ],
             google: true),
        Site(hosts: ["chimica-online.it"], answered: [], google: true),
        Site(hosts: ["eltiempo.com"], answered: [], google: false, piano: true),
    ]

    /// Test runs can make a local host one of the listed sites, with every
    /// neutraliser of the first entry (`test.adWallHosts`).
    static var sitesThisRun: [Site] {
        guard Store.testing, let extra = Store.settings.stringArray(forKey: "test.adWallHosts"), !extra.isEmpty
        else { return sites }
        return sites + [Site(hosts: extra, answered: sites[0].answered, google: true)]
    }

    static func site(for host: String?) -> Site? {
        guard let host = host?.lowercased() else { return nil }
        return sitesThisRun.first { site in
            site.hosts.contains { host == $0 || host.hasSuffix("." + $0) }
        }
    }

    /// The script for the next document of a tab on `host`: none while
    /// Shield is off or paused there, or for a site not listed.
    @MainActor
    static func scripts(for host: String?) -> [WKUserScript] {
        guard Shield.shared.enabled, !Shield.shared.isPaused(on: host), let site = site(for: host) else { return [] }
        return [Armed.script(page(site), .atDocumentStart, mainFrameOnly: true, in: .page)]
    }

    static func json(_ value: Any) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: value)) ?? Data("[]".utf8)
        return String(data: data, encoding: .utf8) ?? "[]"
    }

    /// In the page's own world, before any of its scripts.
    static func page(_ site: Site) -> String {
        """
        (function () {
          'use strict';
          var hosts = \(json(site.hosts)), here = location.hostname;
          if (!hosts.some(function (h) { return here === h || here.slice(-h.length - 1) === '.' + h; })) return;
          var apply = Reflect.apply, define = Object.defineProperty;
          var answered = \(json(site.answered));
          function tested(u) {
            try {
              var url = String(new URL(u, location.href));
              return answered.some(function (a) { return url.indexOf(a) === 0; });
            } catch (e) { return false; }
          }
          if (answered.length) {
            try {
              var fetch = window.fetch;
              if (typeof fetch === 'function') {
                window.fetch = ({ fetch(input, init) {
                  var u = typeof input === 'string' || input instanceof URL ? input : input && input.url;
                  if (u && tested(u)) return Promise.resolve(new Response('', { status: 200, statusText: 'OK' }));
                  return apply(fetch, this, arguments);
                } }).fetch;
              }
            } catch (e) {}
            try {
              var X = XMLHttpRequest.prototype, open = X.open, send = X.send, asked = new WeakMap();
              X.open = ({ open(method, u) {
                if (tested(u)) asked.set(this, String(new URL(u, location.href))); else asked.delete(this);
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
          }
          if (\(site.google ? "true" : "false")) {
            // googletag as gpt.js leaves it, whoever sets it and when.
            try {
              if (!Object.prototype.hasOwnProperty.call(window, 'googletag')) {
                var tag;
                var version = ({ getVersion() { return ''; } }).getVersion;
                var fill = function (v) {
                  try { if (v && typeof v === 'object' && typeof v.getVersion !== 'function') v.getVersion = version; } catch (e) {}
                  return v;
                };
                define(window, 'googletag', {
                  get: function () { return tag; },
                  set: function (v) { tag = fill(v); },
                  enumerable: true, configurable: true
                });
              }
            } catch (e) {}
            // adsbygoogle as an empty queue: pushed to, never read.
            try { if (window.adsbygoogle === undefined) window.adsbygoogle = []; } catch (e) {}
          }
          if (\(site.piano ? "true" : "false")) {
            try {
              if (window.blockAdBlock === undefined) {
                var clear = [];
                window.blockAdBlock = {
                  setOptions: function () { return this; },
                  log: function () {},
                  on: function (detected, f) { if (!detected) clear.push(f); return this; },
                  onDetected: function () { return this; },
                  onNotDetected: function (f) { clear.push(f); return this; },
                  check: function () { clear.forEach(function (f) { if (typeof f === 'function') f(); }); return true; }
                };
              }
            } catch (e) {}
          }
        })();
        """
    }
}
