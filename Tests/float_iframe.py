#!/usr/bin/env python3
"""Floating video for a player inside a cross-origin iframe, as Google Drive's
video player lives in a youtube.googleapis.com frame (#851).

Build first (`./build.sh`), then `python3 Tests/float_iframe.py`.
Two local HTTP servers on different ports give the page and its embedded player
distinct origins. In a hidden probe, the test checks that manual float (⇧⌘P /
`float lift`) lifts the cross-origin iframe video into Search's floating
window, stretches the iframe to fill the floating view, and `float return`
lands it cleanly and restores the iframe's size.
"""
import functools
import json
import shutil
import sys
import tempfile
import threading
import time
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("float-iframe")

PLAYER_HTML = """<!doctype html><meta charset=utf-8><title>player</title>
<style>
  html, body { margin: 0; width: 100%; height: 100%; background: #111; overflow: hidden; }
  .chrome { height: 40px; background: #333; color: #fff; }
  video { width: 100%; height: calc(100% - 40px); display: block; }
</style>
<div class="chrome">player chrome</div>
<video id="v" muted playsinline></video>
<canvas width="320" height="180" style="display:none"></canvas>
<script>
var c = document.querySelector('canvas'), g = c.getContext('2d'), n = 0;
setInterval(function () {
  g.fillStyle = 'hsl(' + (n++ * 7 % 360) + ',70%,50%)';
  g.fillRect(0, 0, 320, 180);
}, 40);
var v = document.getElementById('v');
v.srcObject = c.captureStream(25);
v.play();
</script>"""

PARENT_HTML = """<!doctype html><meta charset=utf-8><title>drive-like</title>
<style>
  body { margin: 0; font: 14px system-ui; }
  .bar { height: 56px; background: #eee; }
  .wrap { position: relative; width: 640px; height: 360px; margin: 40px auto; overflow: hidden; transform: translateZ(0); }
  iframe { width: 100%; height: 100%; border: 0; display: block; }
</style>
<div class="bar">Drive header</div>
<div class="wrap">
  <iframe id="player" src="__FRAME_URL__" allow="autoplay; picture-in-picture"></iframe>
</div>"""

IFRAME_BOX = """(function(){
  var f = document.getElementById('player');
  var r = f.getBoundingClientRect();
  return JSON.stringify({
    x: Math.round(r.left), y: Math.round(r.top),
    w: Math.round(r.width), h: Math.round(r.height),
    iw: innerWidth, ih: innerHeight,
    floating: document.documentElement.classList.contains('office-floating')
  });
})()"""


def serve_dir(path):
    class Quiet(SimpleHTTPRequestHandler):
        def log_message(self, *args):
            pass

    handler = functools.partial(Quiet, directory=str(path))
    server = ThreadingHTTPServer(("127.0.0.1", 0), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


def main():
    parent_dir = Path(tempfile.mkdtemp(prefix="float-iframe-parent-"))
    frame_dir = Path(tempfile.mkdtemp(prefix="float-iframe-child-"))
    frame_srv = serve_dir(frame_dir)
    parent_srv = serve_dir(parent_dir)

    (frame_dir / "player.html").write_text(PLAYER_HTML)
    (parent_dir / "index.html").write_text(
        PARENT_HTML.replace("__FRAME_URL__", f"http://127.0.0.1:{frame_srv.server_port}/player.html")
    )

    parent_url = f"http://127.0.0.1:{parent_srv.server_port}/index.html"

    t = sv.T()
    try:
        sv.setup()
        sv.launch()

        # 1. Manual lift (⇧⌘P) on a cross-origin iframe video.
        tab = sv.cmd({"do": "open", "url": parent_url})["id"]
        sv.cmd({"do": "select", "id": tab})
        time.sleep(1.5)

        before = json.loads(sv.ev(tab, IFRAME_BOX))
        t.ok("before lift: iframe is embedded, not filling viewport",
             before["w"] == 640 and before["h"] == 360 and not before["floating"], before)

        up = sv.cmd({"do": "float", "action": "lift", "wait": 1.5})
        t.ok("manual lift: cross-origin iframe video floats",
             up.get("showing") is True and bool(up.get("floating")), up)

        during = json.loads(sv.ev(tab, IFRAME_BOX))
        t.ok("during float: parent isolates and stretches iframe to viewport",
             during["floating"] is True and abs(during["w"] - during["iw"]) <= 2
             and abs(during["h"] - during["ih"]) <= 2, during)

        # Return to tab and verify restoration.
        back = sv.cmd({"do": "float", "action": "return"})
        time.sleep(1.0)
        t.ok("return: floating window closed",
             back.get("showing") is False and back.get("floating") is False, back)
        after = json.loads(sv.ev(tab, IFRAME_BOX))
        t.ok("after return: parent restored iframe to original size",
             after["floating"] is False and abs(after["w"] - 640) <= 2
             and abs(after["h"] - 360) <= 2, after)

        # 2. Removing the iframe while floating closes the floating window (#851).
        up2 = sv.cmd({"do": "float", "action": "lift", "wait": 1.5})
        t.ok("second lift: cross-origin iframe video floats again",
             up2.get("showing") is True and bool(up2.get("floating")), up2)
        sv.ev(tab, "document.getElementById('player').remove(); 1")
        closed = False
        for _ in range(12):
            time.sleep(0.3)
            if sv.cmd({"do": "float", "action": "showing"}).get("showing") is False:
                closed = True
                break
        t.ok("iframe removed while floating: floating window closes", closed)
    finally:
        sv.quit()
        parent_srv.shutdown()
        frame_srv.shutdown()
        shutil.rmtree(parent_dir, ignore_errors=True)
        shutil.rmtree(frame_dir, ignore_errors=True)
    t.done()


if __name__ == "__main__":
    main()
