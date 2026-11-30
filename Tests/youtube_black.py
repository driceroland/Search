#!/usr/bin/env python3
"""YouTube's video staying black while the page loads (idea 1487), on
youtube.com itself in a hidden, muted probe.

Build first (`./build.sh`), then
`python3 Tests/youtube_black.py [--shield on|off] [--rounds N] [--only SCENARIO]`.
Needs the network. A world of its own (split_view.py's harness, started
hidden). No sound, ever: each tab is muted at WebKit's page level (bench
`mute`) before it goes anywhere, and the player and its <video> are muted
and set to volume 0 before anything is asked to play.

Scenarios, each a watch page reached a different way:
- direct: a full load of /watch?v=… in a fresh tab;
- reused: the same tab, after it already played a video, a full load;
- search: /results?search_query=…, a result clicked (YouTube's own
  in-page navigation);
- related: from a watch page that plays, the first video beside it
  clicked, several in a row (in-page navigation each time);
- home: the home page, a tile clicked, if the home page has any.

For each watch page: within WAIT seconds, does the video's own content
(not an ad) have a picture (videoWidth > 0, readyState >= 2) and does its
clock run; the <video>'s paused, error, readyState, networkState, the
MediaSource's readyState and the player's own state are recorded. A page
whose content never got a picture is a black video.
"""
import argparse
import json
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("yt-black")

ap = argparse.ArgumentParser()
ap.add_argument("--shield", default="on")
ap.add_argument("--rounds", type=int, default=2)
ap.add_argument("--only", default="")
ap.add_argument("--wait", type=float, default=20)
ap.add_argument("--kick", action="store_true", help="on a black page, have the player load the same video again and watch once more")
args = ap.parse_args()
WAIT = args.wait

VIDEOS = ["jNQXAC9IVRw", "dQw4w9WgXcQ", "9bZkp7q19f0", "kJQP7kiw5Fk", "wwYZQjgUljA"]
QUERIES = ["cooking pasta", "space documentary", "guitar lesson", "news today"]

# Muted in every way the page allows; then the player asked to play, as a
# page on screen would on its own (a hidden page doesn't start by itself).
STATE = """(function () {
  var p = document.getElementById('movie_player');
  var v = document.querySelector('#movie_player video') || document.querySelector('video');
  try { if (p && p.mute) { p.mute(); p.setVolume(0); } } catch (e) {}
  if (v) { v.muted = true; v.volume = 0; }
  var ad = !!document.querySelector('#movie_player.ad-showing');
  window.__ytb = window.__ytb || { adSeen: false, firstT: {}, events: {} };
  var log = window.__ytb;
  if (ad) log.adSeen = true;
  if (!log.hooked) {
    log.hooked = true;
    ['emptied', 'loadstart', 'loadedmetadata', 'loadeddata', 'canplay', 'playing', 'waiting', 'stalled', 'error', 'abort', 'suspend', 'pause'].forEach(function (n) {
      document.addEventListener(n, function (e) { if (e.target instanceof HTMLVideoElement) log.events[n] = (log.events[n] || 0) + 1; }, true);
    });
  }
  var st = -9;
  try { st = p && p.getPlayerState ? p.getPlayerState() : -9; } catch (e) {}
  if (v && v.muted && [-1, 5].indexOf(st) >= 0) { try { p.playVideo(); } catch (e) {} }
  var vid = null;
  try { vid = p && p.getVideoData ? p.getVideoData().video_id : null; } catch (e) {}
  var r = { url: location.pathname + location.search, ad: ad, adSeen: log.adSeen, playerState: st, vid: vid, events: log.events,
            hidden: document.visibilityState };
  if (v) {
    var b = []; for (var i = 0; i < v.buffered.length; i++) b.push([+v.buffered.start(i).toFixed(1), +v.buffered.end(i).toFixed(1)]);
    r.v = { rs: v.readyState, ns: v.networkState, w: v.videoWidth, h: v.videoHeight, t: +v.currentTime.toFixed(2),
            paused: v.paused, ended: v.ended, muted: v.muted, vol: v.volume, err: v.error ? v.error.code + ' ' + v.error.message : null,
            src: (v.currentSrc || v.src || '').slice(0, 30), buf: b,
            box: (function () { var q = v.getBoundingClientRect(); return [Math.round(q.width), Math.round(q.height)]; })(),
            frames: v.getVideoPlaybackQuality ? v.getVideoPlaybackQuality().totalVideoFrames : null };
  }
  try {
    var gv = performance.getEntriesByType('resource').filter(function (x) { return /googlevideo\\.com/.test(x.name); });
    var last = gv[gv.length - 1];
    r.gv = { n: gv.length, lastAgo: last ? Math.round(performance.now() - last.responseEnd) : null,
             sabr: gv.filter(function (x) { return /sabr=1/.test(x.name); }).length };
  } catch (e3) {}
  try {
    var e = document.querySelector('.ytp-error'); if (e && e.offsetParent) r.ytError = e.innerText.slice(0, 120);
  } catch (e2) {}
  return r;
})()"""


def ev(id, js):
    try:
        return sv.cmd({"do": "eval", "id": id, "js": js}).get("value")
    except Exception as e:  # noqa: BLE001
        return {"evalError": str(e)}


def watch(id, label, expect=None):
    """Until the content plays with a picture, or WAIT runs out."""
    begun = time.time()
    first_pic = None
    last = {}
    t0 = None
    while time.time() - begun < WAIT:
        time.sleep(0.5)
        s = ev(id, STATE) or {}
        if not isinstance(s, dict):
            continue
        last = s
        v = s.get("v") or {}
        if expect and (expect not in (s.get("url") or "") or s.get("vid") != expect):
            continue
        if s.get("ad"):
            continue
        if v.get("w", 0) > 0 and v.get("rs", 0) >= 2 and v.get("t", 0) > 0.3:
            if t0 is None:
                t0 = v["t"]
                first_pic = round(time.time() - begun, 1)
            elif v["t"] > t0 + 0.5:
                break
    v = last.get("v") or {}
    ok = v.get("w", 0) > 0 and v.get("rs", 0) >= 2 and t0 is not None and v.get("t", 0) > t0
    # Still in an ad YouTube plays (Shield off): a picture, just not the video's yet.
    if not ok and last.get("ad") and v.get("rs", 0) >= 2:
        ok = "ad"
    last = dict(last, pic=first_pic)
    print(f"  {'ok   ' if ok is True else 'in ad' if ok == 'ad' else 'BLACK'} {label}: picture at {first_pic}s  {json.dumps(last)[:900]}", flush=True)
    if not ok and args.kick and expect:
        said = ev(id, "(function(){var p=document.getElementById('movie_player');try{p.loadVideoById(%s,0);return 'kicked'}catch(e){return String(e)}})()" % json.dumps(expect))
        k_ok, k_last = watch_again(id, expect)
        print(f"        kick ({said}): {'plays' if k_ok else 'still black'}", flush=True)
        last = dict(last, kick=k_ok)
    return ok, last


def watch_again(id, expect):
    begun = time.time(); t0 = None; last = {}
    while time.time() - begun < 12:
        time.sleep(0.5)
        s = ev(id, STATE) or {}
        if not isinstance(s, dict) or s.get("vid") != expect or s.get("ad"):
            continue
        last = s; v = s.get("v") or {}
        if v.get("w", 0) > 0 and v.get("rs", 0) >= 2 and v.get("t", 0) > 0.3:
            if t0 is None: t0 = v["t"]
            elif v["t"] > t0 + 0.5: return True, s
    return False, last


def first_link(id, selector, tries=10):
    for _ in range(tries):
        h = pick_link(id, selector)
        if isinstance(h, str):
            return h
        time.sleep(1)
    return None


def pick_link(id, selector):
    js = f"""(function(){{var a=[].slice.call(document.querySelectorAll({json.dumps(selector)})).filter(function(a){{
      var h=a.getAttribute('href')||''; return /^\\/watch\\?v=/.test(h) && !/[&?]list=/.test(h) && a.offsetParent; }});
      window.__pick=(window.__pick||0); var x=a[window.__pick % Math.max(a.length,1)]; window.__pick++;
      if(!x) return null; var h=x.getAttribute('href'); x.click(); return h; }})()"""
    return ev(id, js)


def new_tab(url):
    id = sv.cmd({"do": "open", "url": "about:blank"})["id"]
    m = sv.cmd({"do": "mute", "id": id})
    if not m.get("muted"):
        sys.exit("tab didn't report muted: stopping, nothing plays unmuted")
    time.sleep(0.5)
    sv.cmd({"do": "go", "id": id, "url": url})
    return id


results = []


def note(scenario, ok, s):
    results.append({"scenario": scenario, "ok": ok, "state": s})


def run():
    sv.setup(shield=(args.shield == "on"))
    sv.launch()
    only = args.only
    for r in range(args.rounds):
        print(f"round {r + 1}, shield {args.shield}", flush=True)
        if not only or only == "direct":
            for v in VIDEOS[:3]:
                id = new_tab(f"https://www.youtube.com/watch?v={v}")
                ok, s = watch(id, f"direct fresh tab {v}")
                note("direct", ok, s)
                if not only or only == "reused":
                    nxt = VIDEOS[(VIDEOS.index(v) + 3) % len(VIDEOS)]
                    sv.cmd({"do": "go", "id": id, "url": f"https://www.youtube.com/watch?v={nxt}"})
                    ok, s = watch(id, f"reused tab full load {nxt}", expect=nxt)
                    note("reused", ok, s)
                sv.cmd({"do": "close", "id": id})
        if not only or only in ("search", "related"):
            q = QUERIES[r % len(QUERIES)]
            id = new_tab("https://www.youtube.com/results?search_query=" + q.replace(" ", "+"))
            time.sleep(6)
            h = first_link(id, "ytd-video-renderer a#thumbnail, a#video-title")
            print(f"  search '{q}' → clicked {h}", flush=True)
            if h:
                ok, s = watch(id, f"from search {h}", expect=h.split("v=")[1][:11])
                note("search", ok, s)
                for n in range(6):
                    h = first_link(id, "ytd-compact-video-renderer a, yt-lockup-view-model a, ytd-watch-next-secondary-results-renderer a")
                    print(f"  related {n + 1} → clicked {h}", flush=True)
                    if not h:
                        break
                    ok, s = watch(id, f"related #{n + 1} {h}", expect=h.split("v=")[1][:11])
                    note("related", ok, s)
            sv.cmd({"do": "close", "id": id})
        if not only or only == "home":
            id = new_tab("https://www.youtube.com/")
            time.sleep(6)
            h = first_link(id, "ytd-rich-item-renderer a#thumbnail, ytd-rich-item-renderer a")
            print(f"  home → clicked {h}", flush=True)
            if h:
                ok, s = watch(id, f"from home {h}", expect=h.split("v=")[1][:11])
                note("home", ok, s)
            else:
                print("  home: no tile to click (fresh visitor, empty feed)", flush=True)
            sv.cmd({"do": "close", "id": id})


try:
    run()
finally:
    sv.finish()
    bad = [x for x in results if not x["ok"]]
    slow = [x for x in results if x["ok"] is True and (x["state"].get("pic") or 0) > 4]
    print(f"\nslower than 4 s: {len(slow)}: " + ", ".join(f"{x['scenario']} {x['state'].get('pic')}s" for x in slow))
    print(f"\n{len(results) - len(bad)}/{len(results)} played or in an ad; black: " + ", ".join(f"{x['scenario']}:{(x['state'].get('url') or '')[:30]}" for x in bad))
    out = Path(__file__).resolve().parent.parent / ".build" / f"youtube_black-{args.shield}.json"
    try:
        out.parent.mkdir(exist_ok=True); out.write_text(json.dumps(results, indent=1))
    except OSError:
        pass
# Shield on, a video held for its missing pre-roll is slow even when it
# plays in the end: more than 4 s is a failure there too.
sys.exit(1 if bad or (args.shield == "on" and slow) else 0)
