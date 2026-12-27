#!/usr/bin/env python3
"""A player's controls on the floating video (#2848), off unless turned on.

Build first (`./build.sh`), then `python3 Tests/float_player.py`. Forty seconds of
silent video play in a hidden probe, is lifted into the floating window off
every screen, and the window's buttons and bars are pressed and dragged
through the bench: once for a video in the page, once for one in a frame.
"""
import json
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402
from float_iframe import serve_dir  # noqa: E402

sv.use("float-player")

# Forty seconds of one colour, 160x90, with a sound track of silence: WebKit
# pauses a video with none, or a muted one, once its page is out of sight, as a
# probe's is as soon as the little window closes.
CLIP = """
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
AAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAA
AEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQA
AAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAA
QAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAA
AAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABA
AAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAA
BAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAVAAAABAAAAAQAAAAEAA
AABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAE
AAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAA
AEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAAGHN0Y28AAAAAAAAAAgAACsoAABHiAAAAGnNncGQB
AAAAcm9sbAAAAAIAAAAB//8AAAAcc2JncAAAAAByb2xsAAAAAQAAAToAAAABAAAAPXVkdGEAAAA1bWV0YQAAAAAAAAAhaGRscgAAAAAAAAAAbW
RpcmFwcGwAAAAAAAAAAAAAAAAIaWxzdAAAAAhmcmVlAAAIbW1kYXTeAgBMYXZjNjIuMjguMTAyAAIwQA4BGCAHARggBwEYIAcBGCAHARggBwEY
IAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBw
EYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARgg
BwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHAR
ggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAH
ARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGC
AHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcB
GCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIA
cBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEY
IAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBw
EYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARgg
BwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHAR
ggBwEYIAcAAAKvBgX//6vcRem95tlIt5Ys2CDZI+7veDI2NCAtIGNvcmUgMTY1IHIzMjIyIGIzNTYwNWEgLSBILjI2NC9NUEVHLTQgQVZDIGNv
ZGVjIC0gQ29weWxlZnQgMjAwMy0yMDI1IC0gaHR0cDovL3d3dy52aWRlb2xhbi5vcmcveDI2NC5odG1sIC0gb3B0aW9uczogY2FiYWM9MSByZW
Y9MTYgZGVibG9jaz0xOjA6MCBhbmFseXNlPTB4MzoweDEzMyBtZT11bWggc3VibWU9MTAgcHN5PTEgcHN5X3JkPTEuMDA6MC4wMCBtaXhlZF9y
ZWY9MSBtZV9yYW5nZT0yNCBjaHJvbWFfbWU9MSB0cmVsbGlzPTIgOHg4ZGN0PTEgY3FtPTAgZGVhZHpvbmU9MjEsMTEgZmFzdF9wc2tpcD0xIG
Nocm9tYV9xcF9vZmZzZXQ9LTIgdGhyZWFkcz0zIGxvb2thaGVhZF90aHJlYWRzPTEgc2xpY2VkX3RocmVhZHM9MCBucj0wIGRlY2ltYXRlPTEg
aW50ZXJsYWNlZD0wIGJsdXJheV9jb21wYXQ9MCBjb25zdHJhaW5lZF9pbnRyYT0wIGJmcmFtZXM9OCBiX3B5cmFtaWQ9MiBiX2FkYXB0PTIgYl
9iaWFzPTAgZGlyZWN0PTMgd2VpZ2h0Yj0xIG9wZW5fZ29wPTAgd2VpZ2h0cD0yIGtleWludD0yNTAga2V5aW50X21pbj0xIHNjZW5lY3V0PTQw
IGludHJhX3JlZnJlc2g9MCByY19sb29rYWhlYWQ9NjAgcmM9Y3JmIG1idHJlZT0xIGNyZj00NS4wIHFjb21wPTAuNjAgcXBtaW49MCBxcG1heD
02OSBxcHN0ZXA9NCBpcF9yYXRpbz0xLjQwIGFxPTE6MS4wMACAAAAALmWIgQADP/6EH8ClLwEcdt/3stW7JCSV3afmAOQgBmm+3HM9JsqsgCFA
AlIWcKEAAAAKQZoJLYgr/wAEvAAAAAlBnhCHEGP/B/UAAAAJAZ4YJogr/w2IAAAACQGeGEaIK/8NiQAAAAkBnhhmiCv/DYkAAAAJAZ4YrUgr/w
2JAAAACQGeGM1IK/8NiQAAAAkBnhjtSCv/DYgAAAAJAZ4ZDUgr/w2IARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEY
IAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAH3gIATGF2YzYyLjI4LjEwMgACMEAOARggBwEYIAcBGCAHARggBwEYIA
cBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEY
IAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBw
EYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAH
"""

PLAYER = """<!doctype html><meta charset=utf-8><title>player</title>
<style>body { margin: 0 } video { width: 640px; height: 360px; display: block }</style>
<video muted loop playsinline src="data:video/mp4;base64,__CLIP__"></video>
<script>document.querySelector('video').play()</script>
""".replace("__CLIP__", "".join(CLIP.split()))

FRAMED = """<!doctype html><meta charset=utf-8><title>framed</title>
<iframe src="player.html" allow="autoplay" style="width: 640px; height: 360px; border: 0"></iframe>
"""

STATE = """(function () {
  var frame = document.querySelector('iframe');
  var v = (frame ? frame.contentDocument : document).querySelector('video');
  return JSON.stringify({ at: v.currentTime, paused: v.paused, muted: v.muted, volume: v.volume });
})()"""

HEARD = STATE.replace("return JSON", "v.muted = false; return JSON")


def main():
    pages = tempfile.TemporaryDirectory(prefix="float-player-")
    Path(pages.name, "player.html").write_text(PLAYER)
    Path(pages.name, "framed.html").write_text(FRAMED)
    server = serve_dir(pages.name)
    t = sv.T()

    def player(**what):
        out = sv.cmd({"do": "float", "action": "player", **what})
        time.sleep(0.6)
        return out

    def showing():
        return sv.cmd({"do": "float", "action": "showing"}).get("showing")

    try:
        sv.setup()
        sv.launch()
        for name in ["player", "framed"]:
            tab = sv.cmd({"do": "open", "url": f"http://127.0.0.1:{server.server_port}/{name}.html"})["id"]
            sv.cmd({"do": "select", "id": tab})
            time.sleep(1.5)

            def now():
                return json.loads(sv.ev(tab, STATE))

            def lift():
                return sv.cmd({"do": "float", "action": "lift", "wait": 1.5}).get("showing")

            def near(at, want):
                return want - 0.5 <= at <= want + 4

            # Off, the window is as it was: fifteen seconds, and x lets the
            # video play on in its tab.
            t.ok(f"{name}: the video floats", lift() is True)
            plain = player(on=False)
            t.ok(f"{name}: off, no extra button", plain.get("buttons") == 6, plain)
            try:
                refused = player(press="seek", to=0.5)
            except RuntimeError:
                refused = None
            t.ok(f"{name}: off, no bar to drag", refused is None, refused)
            before = now()["at"]
            player(press="forward")
            t.ok(f"{name}: off, forward goes 15 seconds", near(now()["at"], before + 15), (before, now()))
            sv.ev(tab, HEARD)
            player(press="close")
            t.ok(f"{name}: off, x closes and the video plays on", showing() is False and not now()["paused"], now())

            # Turned on with the window up.
            lift()
            full = player(on=True)
            t.ok(f"{name}: on, the speaker shows at once", full.get("buttons") == 7, full)
            # The bar is there once the page has said how long the video is.
            player(press="forward")
            player(press="seek", to=0.5)
            t.ok(f"{name}: the bar seeks", near(now()["at"], 20), now())
            before = now()["at"]
            player(press="forward")
            t.ok(f"{name}: forward goes 10 seconds", near(now()["at"], before + 10), (before, now()))
            before = now()["at"]
            player(press="back")
            t.ok(f"{name}: back goes 10 seconds", near(now()["at"], before - 10), (before, now()))

            player(press="volume", to=0.4)
            state = now()
            t.ok(f"{name}: the volume bar is heard", abs(state["volume"] - 0.4) < 0.03 and not state["muted"], state)
            player(press="speaker")
            t.ok(f"{name}: the speaker mutes", now()["muted"] is True, now())
            player(press="speaker")
            state = now()
            t.ok(f"{name}: and brings the same volume back", not state["muted"] and abs(state["volume"] - 0.4) < 0.03, state)
            t.ok(f"{name}: playing through all of it", not state["paused"], state)

            player(press="minimize")
            t.ok(f"{name}: - puts it back playing", showing() is False and not now()["paused"], now())
            time.sleep(1)
            lift()
            player(press="close")
            t.ok(f"{name}: x closes with it paused", showing() is False and now()["paused"] is True, now())
            sv.cmd({"do": "close", "id": tab})
    finally:
        t.done()
        sv.finish()
        server.shutdown()
        pages.cleanup()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
