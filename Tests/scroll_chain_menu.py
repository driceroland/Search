#!/usr/bin/env python3
"""A small scrolling menu over a long page, scrolled past its end (idea 1492).
In a hidden probe.

Build first (`./build.sh`), then `python3 Tests/scroll_chain_menu.py`, or
with `youtube` to also read YouTube's own settings menu in a muted tab.

YouTube's settings menu (quality, speed) scrolled to its end and the page
behind it went on scrolling. That is the web's scroll chaining: a box at its
end hands the wheel to the page, in Safari and Chrome alike, unless the box
says overscroll-behavior: contain. The stand-in is a menu 200 points high
with 800 of items, fixed over the middle of a 4000-point page, with and
without contain, and a page with a wheel listener that isn't passive (the
kind where WebKit once stopped wheel scrolling over overscroll-behavior,
see Swipe.calm). Each is scrolled with a trackpad (one gesture to the end,
then a second) and with mouse wheel notches, glided and not.
"""
import json
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("scroll-chain")


def menu_page(contain, listener):
    style = "overscroll-behavior: contain;" if contain else ""
    script = "<script>addEventListener('wheel', () => {}, {passive: false})</script>" if listener else ""
    items = "".join(f"<div class=item>{n}</div>" for n in range(20))
    return f"""<!doctype html><title>menu</title><style>
body {{ margin: 0; height: 4000px; background: linear-gradient(#fff, #ccc); }}
#menu {{ position: fixed; left: calc(50% - 150px); top: calc(50% - 100px); width: 300px; height: 200px;
  overflow-y: auto; background: #222; color: #fff; {style} }}
.item {{ height: 40px; line-height: 40px; padding: 0 12px; }}
</style><div id=menu>{items}</div>{script}"""


def player_page():
    """YouTube's settings menu as YouTube builds it: the panel scrolls, no
    overscroll-behavior of its own."""
    items = "".join(f"<div class=ytp-menuitem>{n}</div>" for n in range(20))
    return f"""<!doctype html><title>player</title><style>
body {{ margin: 0; height: 4000px; }}
.ytp-settings-menu {{ position: fixed; left: calc(50% - 150px); top: calc(50% - 100px); width: 300px; height: 200px; overflow: hidden; }}
.ytp-panel {{ position: absolute; bottom: 0; right: 0; width: 300px; height: 200px; overflow: hidden auto; }}
.ytp-menuitem {{ height: 40px; }}
</style><div class=ytp-settings-menu><div id=menu class=ytp-panel><div class=ytp-panel-menu>{items}</div></div></div>
<script>addEventListener('wheel', () => {{}}, {{passive: false}})</script>"""


class Site(BaseHTTPRequestHandler):
    def do_GET(self):
        q = self.path.split("?", 1)[1] if "?" in self.path else ""
        body = (player_page() if self.path.startswith("/player") else menu_page("contain" in q, "listener" in q)).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


STATE = "JSON.stringify([document.getElementById('menu').scrollTop, scrollY])"


def state(id):
    menu, page = json.loads(sv.ev(id, STATE))
    return menu, page


def reset(id):
    sv.ev(id, "document.getElementById('menu').scrollTop = 0; scrollTo(0, 0); 1")
    time.sleep(0.4)


def trackpad(id):
    """Two gestures down: the first well past the menu's end, then another."""
    reset(id)
    sv.cmd({"do": "wheel", "id": id, "dy": -1500, "steps": 15, "ms": 300})
    time.sleep(0.6)
    first = state(id)
    sv.cmd({"do": "wheel", "id": id, "dy": -400, "steps": 8, "ms": 200})
    time.sleep(0.6)
    return first, state(id)


def notches(id, smooth):
    """Thirty notches down, a line each: 1200 points over a menu of 600."""
    reset(id)
    sv.cmd({"do": "notches", "id": id, "smooth": smooth, "notches": 30, "gap": 60})
    time.sleep(0.6)
    return state(id)


def youtube(t):
    """YouTube's own settings menu: what overscroll-behavior it has."""
    id = sv.cmd({"do": "open", "url": "about:blank"})["id"]
    if not sv.cmd({"do": "mute", "id": id}).get("muted"):
        sys.exit("tab didn't report muted: stopping, nothing plays unmuted")
    sv.cmd({"do": "go", "id": id, "url": "https://www.youtube.com/watch?v=aqz-KE-bpKQ"})
    js = """(function () {
      var v = document.querySelector('video'); if (v) { v.muted = true; v.volume = 0; v.pause(); }
      var p = document.getElementById('movie_player'); try { if (p && p.mute) { p.mute(); p.pauseVideo(); } } catch (e) {}
      // The panel is what scrolls (overflow-y: auto); the menu inside it doesn't.
      var m = document.querySelector('.ytp-settings-menu .ytp-panel');
      if (!m) return null;
      var s = getComputedStyle(m), w = getComputedStyle(document.querySelector('.ytp-settings-menu'));
      return JSON.stringify({menu: [s.overflowY, s.overscrollBehaviorY], wrapper: [w.overflowY, w.overscrollBehaviorY],
        root: getComputedStyle(document.documentElement).overscrollBehaviorY});
    })()"""
    got = None
    for _ in range(60):
        got = sv.ev(id, js)
        if got: break
        time.sleep(0.5)
    print("  YouTube's settings menu:", got)
    t.ok("YouTube's settings panel scrolls, and contains its scroll", bool(got) and json.loads(got)["menu"][1] == "contain"
         and json.loads(got)["menu"][0] in ("auto", "scroll") and json.loads(got)["root"] == "auto", got)
    return json.loads(got) if got else None


def main():
    t = sv.T()
    site = ThreadingHTTPServer(("127.0.0.1", 0), Site)
    threading.Thread(target=site.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{site.server_port}/menu"
    try:
        sv.setup()
        import os, subprocess
        if os.environ.get("BOUNCE"):
            # Settings' bounce at the top and bottom, as WebKit has it by default.
            subprocess.run(["defaults", "write", sv.SUITE, "pages.bounce", "-bool", "true"])
        # localhost stands in for YouTube (YouTubeAds.hostsThisRun); 127.0.0.1 doesn't.
        subprocess.run(["defaults", "write", sv.SUITE, "test.youtubeHosts", "-array", "localhost"])
        sv.launch()
        port = site.server_port
        for host, youtube_host in (("localhost", True), ("127.0.0.1", False)):
            id = sv.cmd({"do": "open", "url": f"http://{host}:{port}/player"})["id"]
            sv.cmd({"do": "wait", "id": id, "seconds": 10})
            time.sleep(0.5)
            said = sv.ev(id, "getComputedStyle(document.getElementById('menu')).overscrollBehaviorY")
            t.ok(f"YouTube's settings panel on {host}: overscroll-behavior {'contain' if youtube_host else 'left as it was'}",
                 said == ("contain" if youtube_host else "auto"), said)
            for smooth in (False, True):
                got = notches(id, smooth)
                print(f"  player on {host}, notches, smooth {smooth}: {got}")
                if youtube_host:
                    t.ok(f"YouTube's settings menu: notches (smooth {smooth}) stop at its end, the page stays", got == (600, 0), got)
                else:
                    t.ok(f"the same menu on another site: the page scrolls on as before", got[0] == 600 and got[1] > 0, got)
            first, second = trackpad(id)
            print(f"  player on {host}, trackpad: {first} {second}")
            if youtube_host:
                t.ok("YouTube's settings menu: trackpad gestures past its end leave the page", second == (600, 0), (first, second))
            sv.cmd({"do": "close", "id": id})
        for query, contained in (("", False), ("?contain", True), ("?contain&listener", True), ("?listener", False)):
            id = sv.cmd({"do": "open", "url": base + query})["id"]
            sv.cmd({"do": "wait", "id": id, "seconds": 10})
            time.sleep(0.5)
            name = query or "plain"
            first, second = trackpad(id)
            print(f"  {name} trackpad: after the first gesture {first}, after the second {second}")
            # Without contain these gestures reach the page; how (even within
            # the first gesture, or past the menu with a wheel listener) is
            # plain WebKit's doing with made-up events in a view on no
            # screen: Tests/ScrollPlain gives the same numbers. Printed only.
            if contained:
                t.ok(f"{name}: gestures past the end leave the page where it was", first == (600, 0) and second == (600, 0), (first, second))
            else:
                t.ok(f"{name}: gestures past the end scroll the page (the web's chaining)", second[1] > 0, second)
            for smooth in (False, True):
                got = notches(id, smooth)
                print(f"  {name} notches, smooth {smooth}: {got}")
                if contained:
                    t.ok(f"{name}: notches (smooth {smooth}) take the menu to its end and leave the page", got == (600, 0), got)
                else:
                    t.ok(f"{name}: notches (smooth {smooth}) go on into the page", got[0] == 600 and got[1] > 0, got)
            sv.cmd({"do": "close", "id": id})
        if "youtube" in sys.argv[1:]:
            youtube(t)
    finally:
        sv.finish()
        site.shutdown()
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
