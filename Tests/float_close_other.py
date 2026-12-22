#!/usr/bin/env python3
"""Closing another tab with its cross leaves the video you are watching where
it is (idea 1233, #1783).

Build first (`./build.sh`), then `python3 Tests/float_close_other.py`. In a
hidden probe with the tabs across the top and the video popping out on its
own, a local page plays a silent video (a canvas's stream, no sound track,
the tab muted) in tab A. The bench's `cross` clicks tab B's cross: the
press and the release go to the cross, and B's own press and click under it
hear them as the window lets them, asking CloseClick.holds as they do. B
closes, A stays the tab on screen and is never left, and nothing floats.
With `unguarded` the click goes to B first, as before: B comes forward,
then closes. `float leave` first checks the same video does float when A
really is left. `swift test --filter CloseClickTests` checks the window's
own dispatch of the click, which a hidden probe's window doesn't do.
"""
import functools
import shutil
import sys
import tempfile
import threading
import time
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("float-close-other")

PAGE = """<!doctype html><meta charset=utf-8><title>video</title>
<style>body{margin:0}video{width:640px;height:360px;display:block}</style>
<video playsinline></video>
<canvas width=320 height=180 style="display:none"></canvas>
<script>
var c=document.querySelector('canvas'),g=c.getContext('2d'),n=0;
setInterval(function(){g.fillStyle='hsl('+(n++*7%360)+',70%,50%)';g.fillRect(0,0,320,180);},40);
var v=document.querySelector('video'); v.srcObject=c.captureStream(25); v.volume=1; v.play();
</script>"""
PLAYING = "(function(){var v=document.querySelector('video');return !!v&&!v.paused&&v.readyState>=2})()"


def main():
    pages = tempfile.mkdtemp(prefix="search-float-close-")
    Path(pages, "video.html").write_text(PAGE)
    Path(pages, "other.html").write_text("<!doctype html><meta charset=utf-8><title>other</title><p>another page")

    class Quiet(SimpleHTTPRequestHandler):
        def log_message(self, *args):
            pass
    server = ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Quiet, directory=pages))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{server.server_port}"
    t = sv.T()
    try:
        sv.setup(**{"sidebar": False, "float.leave": True, "float.away": False, "autoplay.127.0.0.1": True})
        sv.launch()
        sv.cmd({"do": "window"}); time.sleep(1)

        def video():
            tab = sv.sp("open", url=f"{base}/other.html?a")["resultID"]
            sv.cmd({"do": "mute", "id": tab})
            sv.ev(tab, f"location.replace({base + '/video.html'!r}); 1")
            for _ in range(20):
                time.sleep(0.5)
                if sv.ev(tab, PLAYING) is True:
                    break
            time.sleep(1)
            return tab

        def play(tab):
            sv.ev(tab, "document.querySelector('video').play(); 1")
            for _ in range(10):
                if sv.ev(tab, PLAYING) is True:
                    return True
                time.sleep(0.3)
            return False

        def home(tab):
            if sv.cmd({"do": "float", "action": "showing"}).get("showing"):
                sv.cmd({"do": "select", "id": tab})
                time.sleep(1.5)
            sv.cmd({"do": "select", "id": tab})
            return play(tab)

        # The video floats when its tab is really left: the page is one that
        # floats, so nothing floating below is the fix, not the page.
        a = video()
        b = sv.sp("open", url=f"{base}/other.html?b", foreground=False)["resultID"]
        left = sv.cmd({"do": "float", "action": "leave", "to": b, "wait": 2})
        t.ok("leaving A for B floats A's video", left.get("showing") is True and left.get("playing") is True, left)
        t.ok("back on A, its video plays at home", home(a) and not sv.cmd({"do": "float", "action": "showing"}).get("showing"))

        # As before: B's cross heard by B too, which came forward first.
        r = sv.cmd({"do": "cross", "id": b, "unguarded": True, "wait": 2})
        print("      unguarded:", r)
        t.ok("unguarded, B came forward before closing (the bug)", b in r.get("seen", []) and r.get("closed") is True, r)
        print("      unguarded, A's video floated:", r.get("showing"))
        t.ok("A plays at home again", home(a))

        # B's cross clicked while A plays.
        b = sv.sp("open", url=f"{base}/other.html?b2", foreground=False)["resultID"]
        time.sleep(0.8)
        t.ok("A plays before B's cross is clicked", sv.ev(a, PLAYING) is True)
        r = sv.cmd({"do": "cross", "id": b, "wait": 2})
        print("     ", r)
        t.ok("B's own press and click stand back", r.get("heard") == [], r)
        t.ok("B closed", r.get("closed") is True and r.get("tabsAfter") == r.get("tabsBefore", 0) - 1, r)
        t.ok("A stays the tab on screen", r.get("active") == a, r)
        t.ok("B was never brought forward", b not in r.get("seen", []), r)
        t.ok("no video floats", r.get("showing") is False and r.get("floating") == "", r)
        t.ok("the cross's click is over after", r.get("later") is False, r)
        t.ok("A's video still plays in its tab", sv.ev(a, PLAYING) is True)

        # The cross of the tab you are on still closes it.
        c = sv.sp("open", url=f"{base}/other.html?c", foreground=True)["resultID"]
        time.sleep(0.8)
        r = sv.cmd({"do": "cross", "id": c})
        print("     ", r)
        t.ok("the current tab's cross closes it", r.get("closed") is True, r)
        t.ok("and moves on to another tab", r.get("active") not in ("", c), r)
    finally:
        t.done()
        sv.finish()
        server.shutdown()
        shutil.rmtree(pages, ignore_errors=True)
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
