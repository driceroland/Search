#!/usr/bin/env python3
"""Vertical scrolling inside grids must not trigger two-finger swipe back.

Build first (`./build.sh debug`), then `python3 Tests/swipe_grid_vertical.py`.
Uses the split suite's hidden probe harness: no window made or shown,
everything removed afterwards.

Covers:
- a 2D scrollable grid at its left edge (`scrollLeft = 0`) scrolled vertically
  after a slight initial sideways wobble (slow and flicked): never back;
- the same grid swiped cleanly sideways at its left edge with no
  overscroll-behavior: still goes back, as in Safari;
- a 2D scrollable grid with `overscroll-behavior: contain` or
  `overscroll-behavior-x: contain` at its left edge: sideways swipe stays;
- a non-scrolling wrapper with `overscroll-behavior: none` both ways: still
  goes back (idea 1249);
- a custom/canvas grid with `overscroll-behavior-x: contain` on the grid box:
  sideways swipe stays;
- a wheel-handler grid scrolled vertically after a sideways wobble, or with
  diagonal `|dx| == |dy|` events after a sideways lead: never back;
- a scrollable grid inside open Shadow DOM (mid-scroll, and with
  `overscroll-behavior: contain` at its edge): stays; at its edge without
  overscroll-behavior: goes back.
"""
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("swipe-grid-vertical")

HEAD = "<!doctype html><meta charset=utf-8><style>html,body{margin:0;height:100%;font:14px system-ui}</style>"
PAGES = {
    "/start": HEAD + "<title>start</title><p>start",
    # Native 2D scrollable grid (`overflow: auto` in both axes).
    "/native": HEAD + """<title>native</title>
<div id=g style="overflow:auto;width:100vw;height:100vh">
  <div style="width:4000px;height:6000px;background:repeating-linear-gradient(90deg,#eee 0 120px,#ddd 120px 240px)"></div>
</div>
<script>
var q = new URLSearchParams(location.search), g = document.getElementById('g');
if (q.get('ob')) g.style.overscrollBehavior = q.get('ob');
if (q.get('obx')) g.style.overscrollBehaviorX = q.get('obx');
g.scrollLeft = +(q.get('at') || 0);
</script>""",
    # Non-scrolling wrapper with `overscroll-behavior: none` both ways (app shell).
    "/wrapper": HEAD + """<title>wrapper</title>
<div style="overscroll-behavior:none;width:100vw;height:100vh">nothing sideways</div>""",
    # Non-scrolling canvas/custom grid that declares sideways-only overscroll containment.
    "/custom-obx": HEAD + """<title>custom-obx</title>
<div style="overflow:hidden;overscroll-behavior-x:contain;width:100vw;height:100vh">canvas grid</div>""",
    # JS wheel-handler grid calling preventDefault on every wheel event.
    "/jsgrid": HEAD + """<title>jsgrid</title>
<div id=g style="overflow:hidden;width:100vw;height:100vh">js grid</div>
<script>
document.getElementById('g').addEventListener('wheel', function (e) {
  e.preventDefault();
}, { passive: false });
</script>""",
    # Scrollable grid inside an open Shadow DOM host.
    "/shadow": HEAD + """<title>shadow</title>
<div id=host style="width:100vw;height:100vh"></div>
<script>
var q = new URLSearchParams(location.search);
var root = document.getElementById('host').attachShadow({ mode: 'open' });
var g = document.createElement('div');
g.style.cssText = 'overflow:auto;width:100vw;height:100vh';
if (q.get('ob')) g.style.overscrollBehavior = q.get('ob');
var inner = document.createElement('div');
inner.style.cssText = 'width:4000px;height:6000px';
g.appendChild(inner);
root.appendChild(g);
g.scrollLeft = +(q.get('at') || 0);
</script>""",
}


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        body = PAGES.get(self.path.split("?")[0], PAGES["/start"]).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"http://localhost:{srv.server_port}"

t = sv.T()


def ev(id, js):
    return sv.cmd({"do": "eval", "id": id, "js": js}).get("value")


def path(id):
    return ev(id, "location.pathname")


# Vertical scroll that wobbles sideways for its first few points (slow & flick).
WOBBLE_VERTICAL_SLOW = {"leadX": 12, "lead": -2, "dx": 75, "dy": -360, "steps": 18, "ms": 420, "glide": 12}
WOBBLE_VERTICAL_FLICK = {"leadX": 10, "lead": -2, "dx": 35, "dy": -220, "steps": 8, "ms": 180, "glide": 12}
# Sideways lead followed by |dx| == |dy| diagonal events (tests onWheel + heard fallback).
WOBBLE_DIAGONAL_EQUAL = {"leadX": 18, "lead": -2, "dx": 45, "dy": -45, "steps": 10, "ms": 220, "glide": 8}
SIDEWAYS = {"dx": 300, "dy": 0, "steps": 16, "ms": 400, "glide": 12}
TILTED = {"dx": 200, "dy": -100, "steps": 16, "ms": 400, "glide": 8}

CASES = [
    ("native 2D grid at edge, vertical scroll after sideways wobble", "/native?at=0", WOBBLE_VERTICAL_SLOW, False),
    ("native 2D grid at edge, vertical flick after sideways wobble", "/native?at=0", WOBBLE_VERTICAL_FLICK, False),
    ("native 2D grid at edge, clean sideways swipe still goes back", "/native?at=0", SIDEWAYS, True),
    ("native 2D grid with overscroll-behavior: contain, sideways swipe stays", "/native?at=0&ob=contain", SIDEWAYS, False),
    ("native 2D grid with overscroll-behavior: contain, tilted swipe stays", "/native?at=0&ob=contain", TILTED, False),
    ("native 2D grid with overscroll-behavior-x: contain, sideways swipe stays", "/native?at=0&obx=contain", SIDEWAYS, False),
    ("non-scrolling wrapper with overscroll-behavior: none both ways goes back", "/wrapper", SIDEWAYS, True),
    ("custom grid with overscroll-behavior-x: contain stays", "/custom-obx", SIDEWAYS, False),
    ("JS grid, vertical scroll after sideways wobble stays", "/jsgrid", WOBBLE_VERTICAL_SLOW, False),
    ("JS grid, sideways lead then equal diagonal events stays", "/jsgrid", WOBBLE_DIAGONAL_EQUAL, False),
    ("Shadow DOM grid mid-scroll, sideways swipe stays", "/shadow?at=2000", SIDEWAYS, False),
    ("Shadow DOM grid at edge with overscroll-behavior: contain stays", "/shadow?at=0&ob=contain", SIDEWAYS, False),
    ("Shadow DOM grid at edge without overscroll-behavior goes back", "/shadow?at=0", SIDEWAYS, True),
]


def run(page, swipe):
    tab = sv.cmd({"do": "open", "url": f"{BASE}/start"})["id"]
    sv.cmd({"do": "wait", "id": tab, "seconds": 5})
    sv.cmd({"do": "go", "id": tab, "url": f"{BASE}{page}"})
    sv.cmd({"do": "wait", "id": tab, "seconds": 5})
    time.sleep(0.8)
    before = path(tab)
    sv.cmd({"do": "wheel", "id": tab, **swipe})
    time.sleep(2.2)
    after = path(tab)
    sv.cmd({"do": "close", "id": tab})
    time.sleep(0.3)
    return before, after


def main():
    only = sys.argv[1:]
    try:
        sv.setup()
        sv.launch()
        sv.cmd({"do": "ui", "swipepages": True})
        time.sleep(0.3)
        for name, page, swipe, goes in CASES:
            if only and not any(o in name for o in only):
                continue
            before, after = run(page, swipe)
            went = after == "/start"
            print(f"    {name}: {before} -> {after}")
            t.ok(f"{name}: {'back' if goes else 'stays'}", before == page.split("?")[0] and went == goes, (before, after))
    finally:
        t.done()
        sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
