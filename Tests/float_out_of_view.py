#!/usr/bin/env python3
"""Automatically pop out the playing video when… › I scroll down the page, and
› Another app covers the video (OutOfView.swift), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/float_out_of_view.py`. A
hidden probe's window is never in view: the bench's `seam` tells it it is in
sight, and `outofview` puts make-believe windows over it, as fractions of its
frame. A test run puts nothing in picture in picture on anybody's screen:
the watch says it would have (`did`), and Search's own window opens off every
screen.

Checked: a playing video in sight stays; 42% scrolled away it stays; all
of it scrolled away it goes (into picture in picture), flying out from the
page's top edge; not taken out, it waits until it has been in sight again
before going a second time; 47% scrolled away it goes; covered a little it
stays; covered most of the way by another window it floats in Search's
window, and comes back once uncovered; brought back by hand, the page goes to
it; with only Another app covers the video on, scrolling leaves it alone; put
back from another tab, that tab's video can go; a part scrolled away and a
part covered, it goes once.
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

sv.use("float-out-of-view")

PAGE = """<!doctype html><meta charset=utf-8><title>video</title>
<style>body{margin:0}video{width:640px;height:360px;display:block;background:#000}div{height:4000px}</style>
<video playsinline></video><div></div><canvas width=320 height=180 style="display:none"></canvas>
<script>
var c=document.querySelector('canvas'),g=c.getContext('2d'),n=0;
setInterval(function(){g.fillStyle='hsl('+(n++*7%360)+',70%,50%)';g.fillRect(0,0,320,180);},40);
var v=document.querySelector('video'); v.srcObject=c.captureStream(25); v.play();
</script>"""


def seam(**f):
    return sv.cmd({"do": "seam", **f})


def oov(**f):
    return sv.cmd({"do": "outofview", **f})


def main():
    pages = tempfile.mkdtemp(prefix="search-out-of-view-")
    Path(pages, "video.html").write_text(PAGE)

    class Quiet(SimpleHTTPRequestHandler):
        def log_message(self, *args):
            pass
    server = ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Quiet, directory=pages))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    t = sv.T()
    try:
        sv.setup(**{"float.leave": True, "float.away": True, "float.scrolled": True}); sv.launch()
        sv.cmd({"do": "window"}); time.sleep(1)
        tab = sv.sp("open", url=f"http://127.0.0.1:{server.server_port}/video.html")["resultID"]
        sv.cmd({"do": "select", "id": tab}); time.sleep(2)
        seam(visible=True)

        def scroll(y, wait=2.5):
            sv.ev(tab, f"window.scrollTo(0, {y}); 0")
            return oov(wait=wait)

        o = oov(over=[], wait=2)
        t.ok("the video plays", o["playing"] is True, o)
        t.ok("in sight, it stays", o["did"] == [] and o["showing"] is False, o)

        o = scroll(150)
        t.ok("42% scrolled away, it stays", o["did"] == [], o)
        o = scroll(2000)
        t.ok("scrolled away, it goes into picture in picture", o["did"] == ["scrolled"], o)
        # Picture in picture flies out from where WebKit says the video is:
        # just inside the edge it left by (NativePiP.inSight), then back.
        source = (Path(__file__).resolve().parent.parent / "Sources/Search/NativePiP.swift").read_text()
        start = source.index('static let inSight = """') + len('static let inSight = """')
        in_sight = source[start:source.index('"""', start)].strip()
        box = "(function(){var b=document.querySelector('video').getBoundingClientRect();return [b.top,b.bottom,b.left,innerHeight]})()"
        before = sv.ev(tab, box)
        moved = sv.ev(tab, f"(function(){{window.__undo=({in_sight})(document.querySelector('video'));return {box}}})()")
        t.ok("out of sight above, it is moved to just inside the top", before[1] < 0 and abs(moved[0]) < 1 and moved[1] <= moved[3] and moved[2] == before[2], (before, moved))
        back = sv.ev(tab, f"(function(){{window.__undo();return {box}}})()")
        style = sv.ev(tab, "document.querySelector('video').getAttribute('style') || ''")
        t.ok("and put back as it was", back == before and "translate" not in style and "transition" not in style, (back, style))
        time.sleep(2.5)
        o = oov(wait=1)
        t.ok("not out, it isn't asked again while still out of sight", o["did"] == ["scrolled"], o)
        o = scroll(0, wait=1.5)
        o = scroll(170)
        t.ok("seen again, then 47% scrolled away: it goes again", o["did"] == ["scrolled", "scrolled"], o)
        time.sleep(2.5)
        scroll(0, wait=1.5)

        o = oov(over=[[0, 0, 0.2, 0.2]], wait=2)
        t.ok("covered a little, it stays", o["did"] == ["scrolled", "scrolled"] and o["showing"] is False, o)
        o = oov(over=[[0, 0, 1, 0.9]], wait=2.5)
        t.ok("covered most of the way, it floats in Search's window", o["did"][-1:] == ["covered"] and o["showing"] is True, o)
        o = oov(over=[], wait=2.5)
        t.ok("uncovered, it comes back into its page", o["did"][-1:] == ["back"] and o["showing"] is False, o)
        # Brought back by hand from picture in picture, still playing: the
        # page goes to where it plays (OutOfView.toVideo).
        oov_source = (Path(__file__).resolve().parent.parent / "Sources/Search/OutOfView.swift").read_text()
        start = oov_source.index('static let toVideo = """') + len('static let toVideo = """')
        to_video = oov_source[start:oov_source.index('"""', start)].strip()
        # Most of the way, not all, and playing, as picture in picture's
        # button leaves it: WebKit pauses this page's silent video, a hidden
        # window's, which a video with sound it doesn't.
        scroll(300, wait=0.5)
        sv.ev(tab, "document.querySelector('video').play(), 1")
        time.sleep(0.5)
        t.ok("with nothing sent out, the page is left alone", sv.ev(tab, to_video) is False)
        sv.ev(tab, "window.__officePictured = document.querySelector('video'), 1")
        found = sv.ev(tab, to_video)
        time.sleep(1.5)
        shown = sv.ev(tab, box)
        t.ok("brought back by hand, the page goes to the video", found is True and shown[0] >= 0 and shown[1] <= shown[3], (found, shown))

        # Another app covers the video, alone: scrolled past the top of the
        # screen is no window's doing.
        def play():
            sv.ev(tab, "document.querySelector('video').play(), 1")

        sv.ev(tab, "window.scrollTo(0, 0); 0"); play()
        had = len(oov(scrolls=False, over=[], wait=1.5)["did"])
        sv.ev(tab, "window.scrollTo(0, 2000); 0"); play()
        o = oov(wait=2.5)
        t.ok("only covering counts: scrolled away, it stays", len(o["did"]) == had and o["showing"] is False, o)
        sv.ev(tab, "window.scrollTo(0, 0); 0"); play()
        o = oov(over=[[0, 0, 1, 0.9]], wait=2.5)
        t.ok("and covered, it still goes", o["did"][had:] == ["covered"] and o["showing"] is True, o)

        # Put back from another tab: the watch lets go of it, and that tab's
        # own video can go (it stayed held until its tab was chosen again).
        other = sv.sp("open", url=f"http://127.0.0.1:{server.server_port}/video.html")["resultID"]
        sv.cmd({"do": "select", "id": other}); time.sleep(2)
        o = oov(over=[], wait=1)
        t.ok("another tab chosen, it stays out", o["showing"] is True and o["floating"].lower().startswith(tab), o)
        o = oov(toggle=True, wait=1.5)
        had = len(o["did"])
        t.ok("put back by hand from there", o["showing"] is False, o)
        sv.ev(other, "document.querySelector('video').play(), 1")
        o = oov(over=[[0, 0, 1, 0.9]], wait=2.5)
        t.ok("then that tab's video goes when covered", o["did"][had:] == ["covered"] and o["floating"].lower().startswith(other), o)
        o = oov(over=[], wait=2.5)
        t.ok("and comes back", o["did"][-1:] == ["back"] and o["showing"] is False, o)

        # A quarter scrolled away and a third covered, both on: out, and out
        # it stays (it went back and out again while nothing moved).
        oov(scrolls=True, wait=0.1)
        sv.ev(other, "window.scrollTo(0, 90); 0")
        sv.ev(other, "document.querySelector('video').play(), 1")
        inner, outer = sv.ev(other, "[innerHeight, outerHeight]")
        had = len(oov(wait=0.1)["did"])
        o = oov(over=[[0, (outer - inner + 150) / outer, 1, 120 / outer]], wait=6)
        t.ok("scrolled and covered a part each, it goes once and stays out", o["did"][had:] == ["covered"] and o["showing"] is True, (o, inner, outer))
        o = oov(over=[], wait=2.5)
        t.ok("uncovered, it comes back though a part is scrolled away", o["did"][had:] == ["covered", "back"] and o["showing"] is False, o)
        oov(real=True); seam(real=True)
    finally:
        t.done(); sv.finish()
        server.shutdown()
        shutil.rmtree(pages, ignore_errors=True)
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
