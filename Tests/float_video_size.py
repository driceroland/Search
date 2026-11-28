#!/usr/bin/env python3
"""The floating video's laid-out size follows the little window (idea 1413).

Build first (`./build.sh`), then `python3 Tests/float_video_size.py`.
Adaptive players (hls.js, dash.js, Shaka, Bitmovin) pick a stream's quality
from the <video> element's own size, clientWidth × devicePixelRatio, and
measure it again on a resize or a ResizeObserver. The isolation used to keep
the video at the size it had in its tab and only scale it to the window, so
a player went on seeing that size however large the window was made. Here
the isolation runs on an ordinary tab of a hidden probe — the floating
window itself is never opened — whose window is then made small and large:
once the page has kept still, the video is laid out at the size it is seen
at, and the page's own ResizeObserver hears it. Muted, with no sound.
"""
import functools
import json
import sys
import tempfile
import threading
import time
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("float-video-size")

ROOT = Path(__file__).resolve().parents[1]
PAGE = """<!doctype html><meta charset=utf-8><title>player</title>
<style>body{margin:0}</style>
<div style="position:relative;width:640px;height:360px;margin:40px auto">
<video muted playsinline style="width:100%;height:100%"></video></div>
<canvas width=320 height=180 style="display:none"></canvas>
<script>
var c=document.querySelector('canvas'),g=c.getContext('2d'),n=0;
setInterval(function(){g.fillStyle='hsl('+(n++*7%360)+',70%,50%)';g.fillRect(0,0,c.width,c.height);},40);
var v=document.querySelector('video'); v.srcObject=c.captureStream(25); v.play();
// What a player measures: the element's size, told by a ResizeObserver.
window.seen=[];
new ResizeObserver(function(){seen.push([v.clientWidth,v.clientHeight])}).observe(v);
window.resizes=0; addEventListener('resize',function(){resizes++});
</script>"""
PROBE = """JSON.stringify((function(){var v=document.querySelector('video'),b=v.getBoundingClientRect();
return {cw:v.clientWidth,ch:v.clientHeight,bw:b.width,bh:b.height,iw:innerWidth,ih:innerHeight,
dpr:devicePixelRatio,seen:seen.slice(-1)[0],resizes:resizes,playing:!v.paused};})())"""


def main():
    pages = tempfile.mkdtemp(prefix="search-float-size-")
    Path(pages, "player.html").write_text(PAGE)

    class Quiet(SimpleHTTPRequestHandler):
        def log_message(self, *args):
            pass
    server = ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Quiet, directory=pages))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    source = (ROOT / "Sources/Search/Float.swift").read_text()
    start = source.index('static let on = """') + len('static let on = """')
    isolate = source[start:source.index('"""', start)].strip().replace("\\\\", "\\")
    start = source.index('static let off = """') + len('static let off = """')
    restore = source[start:source.index('"""', start)].strip().replace("\\\\", "\\")
    t = sv.T()
    try:
        sv.setup(); sv.launch()
        sv.cmd({"do": "resize", "width": 1180, "height": 780, "steps": 2})
        tab = sv.sp("open", url=f"http://127.0.0.1:{server.server_port}/player.html")["resultID"]
        time.sleep(1.5)
        said = sv.cmd({"do": "eval", "id": tab, "js": isolate, "world": "search"}).get("value")
        t.ok("the video floats", isinstance(said, dict) and said.get("floating") is True, said)
        sizes = {}
        # A little window, then one nearly the screen's size, then little again.
        for width, height in [(720, 460), (1500, 950), (820, 520)]:
            sv.cmd({"do": "resize", "width": width, "height": height, "steps": 3})
            time.sleep(1.2)
            p = json.loads(sv.cmd({"do": "eval", "id": tab, "js": PROBE})["value"])
            print(f"  window {width}x{height}: page {p['iw']}x{p['ih']}, video laid out {p['cw']}x{p['ch']}, "
                  f"seen {p['bw']:.0f}x{p['bh']:.0f}, ResizeObserver last {p['seen']}, resizes {p['resizes']}")
            sizes[(width, height)] = p
            # Laid out at the size it is seen at: 16:9 as large as goes whole.
            fit = min(p["iw"] / 16, p["ih"] / 9)
            t.ok(f"{width}x{height}: the video is laid out at the size it is seen",
                 abs(p["cw"] - 16 * fit) <= 2 and abs(p["ch"] - 9 * fit) <= 2
                 and abs(p["cw"] - p["bw"]) <= 2 and abs(p["ch"] - p["bh"]) <= 2 and p["playing"], p)
            t.ok(f"{width}x{height}: the page's ResizeObserver heard it",
                 p["seen"] is not None and abs(p["seen"][0] - p["cw"]) <= 1, p)
        big, small = sizes[(1500, 950)], sizes[(720, 460)]
        t.ok("made larger, a player sees a larger video", big["cw"] > 1.8 * small["cw"], (small["cw"], big["cw"]))
        sv.cmd({"do": "eval", "id": tab, "js": restore, "world": "search"})
        sv.cmd({"do": "resize", "width": 1180, "height": 780, "steps": 2})
        time.sleep(1.5)
        p = json.loads(sv.cmd({"do": "eval", "id": tab, "js": PROBE})["value"])
        t.ok("back in its tab, the video has its own size again", p["cw"] == 640 and p["ch"] == 360, p)
        sv.sp("close", id=tab)
    finally:
        t.done(); sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
