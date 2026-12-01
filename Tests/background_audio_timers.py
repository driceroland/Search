#!/usr/bin/env python3
"""A tab playing sound behind another keeps its timers at full pace (idea 997),
in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/background_audio_timers.py`.
WebKit slows a hidden page's timers to one a second even while it plays, and
a music player that takes a few dozen timer hops between tracks (Spotify's,
pinned behind another tab) sat silent between songs. Run with
SEARCH_MEASURE, so hidden pages are slowed as in the shipped browser. The
sound is digitally silent: nothing is heard. Nothing is shown.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("audio-timers")
t = sv.T()

# Three seconds of digital silence as <audio id=a>, playing (an eval is a
# user gesture, so it may), with the next "track" started on 'ended'.
PLAYER = r"""(function () {
  function track(sec) {
    var r = 8000, n = r * sec, b = new ArrayBuffer(44 + n * 2), d = new DataView(b);
    function s(o, t) { for (var i = 0; i < t.length; i++) d.setUint8(o + i, t.charCodeAt(i)) }
    s(0, 'RIFF'); d.setUint32(4, 36 + n * 2, true); s(8, 'WAVEfmt '); d.setUint32(16, 16, true);
    d.setUint16(20, 1, true); d.setUint16(22, 1, true); d.setUint32(24, r, true); d.setUint32(28, r * 2, true);
    d.setUint16(32, 2, true); d.setUint16(34, 16, true); s(36, 'data'); d.setUint32(40, n * 2, true);
    return URL.createObjectURL(new Blob([b], { type: 'audio/wav' }));
  }
  var a = document.createElement('audio'); a.id = 'a'; document.body.appendChild(a);
  window.tracks = 0;
  a.addEventListener('ended', function () { tracks++; if (tracks < 3) { a.src = track(3); a.play(); } });
  a.src = track(3); a.play(); return 1;
})()"""
# How many zero-delay timer hops the page makes in four seconds.
HOPS = ("window.hops = 0; window.until = Date.now() + 4000;"
        "(function hop() { setTimeout(function () { hops++; if (Date.now() < until) hop(); }, 0); })(); 1")


def ev(id, js): return sv.cmd({"do": "eval", "id": id, "js": js}).get("value")
def np(id): return sv.cmd({"do": "nowplaying", "id": id})
def hops(id):
    ev(id, HOPS); time.sleep(4.5); return ev(id, "hops")


try:
    sv.setup(splitView=False)
    sv.launch(measure=True)
    music = sv.page("music"); sv.cmd({"do": "select", "id": music}); time.sleep(1)
    ev(music, PLAYER); time.sleep(1)
    quiet = sv.page("quiet")
    front = sv.page("front"); sv.cmd({"do": "select", "id": front}); time.sleep(1.5)

    t.ok("playing behind another tab: kept at full pace", np(music).get("pacing") is True, np(music))
    n = hops(music)
    t.ok("playing behind another tab: its timers run at full pace", n > 200, n)
    n = hops(quiet)
    t.ok("a quiet tab behind: slowed as before", n < 40, n)
    # Between tracks the sound stops for a moment: still at full pace.
    time.sleep(6)
    t.ok("moved on to the next tracks by itself", (ev(music, "tracks") or 0) >= 2, ev(music, "tracks"))
    # Done playing: ten seconds later, slowed again.
    time.sleep(14)
    t.ok("quiet for ten seconds: slowed again", np(music).get("pacing") is False, np(music))
    n = hops(music)
    t.ok("quiet for ten seconds: its timers slowed as before", n < 40, n)
finally:
    sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)
