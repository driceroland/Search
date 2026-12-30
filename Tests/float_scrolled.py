#!/usr/bin/env python3
"""Float the video on its own › Float a video you scroll past (ScrolledPast.swift),
in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/float_scrolled.py`. The
bench's `seam` has the page drawn as if seen, and answers what it said
("past"): true, scrolled past its video, false, back to it. A test run puts
nothing in picture in picture on anybody's screen, so that part is by hand.

Checked: off, nothing is said; turned on with the video playing, 42% scrolled
away it stays and 47% it goes, once; back in sight it comes back; a fling past
and back says nothing; paused, it stays, and played again out of sight it
goes; held at the page's edge on its way out it isn't taken for back; the way
out starts just inside the edge it left by and leaves no trace; brought back
by hand, the page goes to the video; turned off, nothing more is said.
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

sv.use("float-scrolled")

# Not muted: only a video that is heard floats on its own (Isolate.real).
PAGE = """<!doctype html><meta charset=utf-8><title>video</title>
<style>body{margin:0}video{width:640px;height:360px;display:block;background:#000}div{height:4000px}</style>
<video playsinline></video><div></div><canvas width=320 height=180 style="display:none"></canvas>
<script>
var c=document.querySelector('canvas'),g=c.getContext('2d'),n=0;
setInterval(function(){g.fillStyle='hsl('+(n++*7%360)+',70%,50%)';g.fillRect(0,0,320,180);},40);
var v=document.querySelector('video'); v.srcObject=c.captureStream(25); v.play();
</script>"""
BOX = "(function(){var b=document.querySelector('video').getBoundingClientRect();return [b.top,b.bottom,b.left,innerHeight]})()"


def script(file, name):
    source = (Path(__file__).resolve().parent.parent / "Sources/Search" / file).read_text()
    start = source.index(f'static let {name} = """') + len(f'static let {name} = """')
    return source[start:source.index('"""', start)].strip()


def main():
    pages = tempfile.mkdtemp(prefix="search-scrolled-")
    Path(pages, "video.html").write_text(PAGE)

    class Quiet(SimpleHTTPRequestHandler):
        def log_message(self, *args):
            pass
    server = ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Quiet, directory=pages))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    t = sv.T()
    try:
        sv.setup(**{"float.leave": False, "autoplay.127.0.0.1": True}); sv.launch()
        sv.cmd({"do": "window"}); time.sleep(1)
        tab = sv.sp("open", url=f"http://127.0.0.1:{server.server_port}/video.html")["resultID"]
        sv.cmd({"do": "select", "id": tab}); time.sleep(1.5)

        def seam(wait=0.8, **f):
            return sv.cmd({"do": "seam", "wait": wait, **f})

        def world(js):
            return sv.cmd({"do": "eval", "id": tab, "js": js, "world": "search"}).get("value")

        def scroll(y, wait=0.8):
            sv.ev(tab, f"window.scrollTo(0, {y}); 0")
            return seam(wait)["past"]

        s = seam(drawn=True, visible=True)
        sv.ev(tab, "document.querySelector('video').play(), 1")
        s = seam()
        t.ok("the video plays", s["playing"] is True, s)
        t.ok("off, nothing is said", scroll(2000) == [])
        scroll(0)

        past = seam(scrolls=True)["past"]
        t.ok("turned on, in sight it stays", past == [], past)
        past = scroll(150)
        t.ok("42% scrolled away, it stays", past == [], past)
        past = scroll(170)
        t.ok("47%, it goes", past == [True], past)
        past = scroll(2000)
        t.ok("further, it isn't said again", past == [True], past)
        past = scroll(0)
        t.ok("in sight again, it comes back", past == [True, False], past)

        sv.ev(tab, "window.scrollTo(0, 2000); setTimeout(function(){window.scrollTo(0, 0)}, 100); 0")
        past = seam()["past"]
        t.ok("a fling past it and back says nothing", past == [True, False], past)

        sv.ev(tab, "document.querySelector('video').pause(), 1")
        past = scroll(2000)
        t.ok("paused, it stays", past == [True, False], past)
        sv.ev(tab, "document.querySelector('video').play(), 1")
        past = seam()["past"]
        t.ok("played again out of sight, it goes", past == [True, False, True], past)

        before = sv.ev(tab, BOX)
        world(f"window.__undo=({script('NativePiP.swift', 'inSight')})(document.querySelector('video')); 0")
        moved = sv.ev(tab, BOX)
        t.ok("on its way out, just inside the top", before[1] < 0 and abs(moved[0]) < 1 and moved[2] == before[2], (before, moved))
        past = seam()["past"]
        t.ok("and not taken for back", past == [True, False, True], past)
        world("window.__undo(); 0")
        style = sv.ev(tab, "document.querySelector('video').getAttribute('style') || ''")
        t.ok("then put back as it was", sv.ev(tab, BOX) == before and "transl" not in style and "transi" not in style, style)
        past = seam()["past"]
        t.ok("still nothing more said", past == [True, False, True], past)

        to_video = script("ScrolledPast.swift", "toVideo")
        t.ok("with nothing sent out, the page is left alone", world(to_video) is False)
        world("window.__officePictured = document.querySelector('video'); 0")
        found = world(to_video)
        past = seam(1.5)["past"]
        shown = sv.ev(tab, BOX)
        t.ok("brought back by hand, the page goes to the video", found is True and shown[0] >= 0 and shown[1] <= shown[3], shown)
        t.ok("and it is back", past == [True, False, True, False], past)

        seam(scrolls=False)
        past = scroll(2000)
        t.ok("turned off, nothing more is said", past == [True, False, True, False], past)
        seam(real=True)
    finally:
        t.done(); sv.finish()
        server.shutdown()
        shutil.rmtree(pages, ignore_errors=True)
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
