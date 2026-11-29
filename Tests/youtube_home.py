#!/usr/bin/env python3
"""YouTube's sponsored tiles and banners hidden by Shield (YouTubeAds.swift,
#1460), on a local stand-in for YouTube's home page, in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/youtube_home.py`. World of
its own (bld-yh-<checkout>), split_view.py's harness. The test settings make
127.0.0.1 one of YouTube's hosts (`test.youtubeHosts`); localhost, the same
server, is "another site". The page has YouTube's home markup: a masthead ad,
a grid of tiles where one cell holds an ad slot, a statement banner section
and a normal shelf section. The probe counts what's on screen and checks the
grid closed up where the sponsored cell was.
"""
import json
import subprocess
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("bld-yh")

def tile(n):
    return (f'<ytd-rich-item-renderer class="normal" style="display:block;width:100px;height:80px">'
            f'<div id="content"><ytd-rich-grid-media><a id="video-title">video {n}</a>'
            f'</ytd-rich-grid-media></div></ytd-rich-item-renderer>')

PAGE = ("""<!doctype html><title>YouTube</title>
<style>ytd-rich-grid-renderer #contents{display:flex;flex-wrap:wrap;width:400px}
ytd-rich-section-renderer{display:block;width:100%;height:60px}</style>
<div id="masthead-ad" style="height:50px"><ytd-video-masthead-ad-v3-renderer style="display:block;height:50px">Ad</ytd-video-masthead-ad-v3-renderer></div>
<ytd-rich-grid-renderer><div id="contents">"""
+ tile(1)
+ """<ytd-rich-item-renderer class="sponsored" style="display:block;width:100px;height:80px"><div id="content">
<ytd-ad-slot-renderer style="display:block"><ytd-in-feed-ad-layout-renderer style="display:block">Sponsored</ytd-in-feed-ad-layout-renderer></ytd-ad-slot-renderer>
</div></ytd-rich-item-renderer>"""
+ tile(2) + tile(3)
+ """<ytd-rich-section-renderer class="banner"><div id="content"><ytd-statement-banner-renderer style="display:block;height:60px">Ad</ytd-statement-banner-renderer></div></ytd-rich-section-renderer>
<ytd-rich-section-renderer class="normal"><div id="content"><ytd-rich-shelf-renderer style="display:block;height:60px">Shorts</ytd-rich-shelf-renderer></div></ytd-rich-section-renderer>"""
+ tile(4) + tile(5)
+ """<ytd-rich-item-renderer class="normal" style="display:block;width:100px;height:80px"><div id="content"><div class="ad-badge">a tile whose class merely contains ad</div></div></ytd-rich-item-renderer>
</div></ytd-rich-grid-renderer>
<ytd-promoted-sparkles-web-renderer style="display:block;height:40px">Ad</ytd-promoted-sparkles-web-renderer>""").encode()

COUNT = """(function(){
 function shown(sel){var n=0;document.querySelectorAll(sel).forEach(function(e){if(e.getBoundingClientRect().height>0)n++});return n}
 var one=document.querySelectorAll('ytd-rich-item-renderer.normal')[0].getBoundingClientRect();
 var two=document.querySelectorAll('ytd-rich-item-renderer.normal')[1].getBoundingClientRect();
 return JSON.stringify({ads:shown('#masthead-ad,ytd-rich-item-renderer.sponsored,ytd-ad-slot-renderer,ytd-rich-section-renderer.banner,ytd-promoted-sparkles-web-renderer'),
   tiles:shown('ytd-rich-item-renderer.normal'), sections:shown('ytd-rich-section-renderer.normal'),
   next:two.left-one.right, top:one.top})})()"""


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200); self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(PAGE))); self.end_headers(); self.wfile.write(PAGE)
    def log_message(self, *a): pass

srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
PORT = srv.server_port


def start(shield=True, paused=None):
    sv.setup(shield=shield)
    subprocess.run(["defaults", "write", sv.SUITE, "test.youtubeHosts", "-array", "127.0.0.1"], check=True)
    if paused:
        subprocess.run(["defaults", "write", sv.SUITE, "shield.paused", "-array", paused], check=True)
    sv.launch()


def counts(host):
    id = sv.cmd({"do": "open", "url": f"http://{host}:{PORT}/"})["id"]
    time.sleep(2.5)
    return json.loads(sv.ev(id, COUNT) or "{}")


t = sv.T()
try:
    start()
    r = counts("127.0.0.1")
    t.ok("youtube: no sponsored tile, banner or masthead ad on screen", r.get("ads") == 0, r)
    t.ok("youtube: every regular tile and the normal shelf stay", r.get("tiles") == 6 and r.get("sections") == 1, r)
    t.ok("youtube: the grid closes up where the sponsored tile was", r.get("next") == 0, r)
    t.ok("youtube: the masthead ad leaves no gap above the grid", r.get("top", 99) < 20, r)
    o = counts("localhost")
    t.ok("another site: untouched", o.get("ads") == 5 and o.get("tiles") == 6, o)
    sv.quit()
    start(shield=False)
    r = counts("127.0.0.1")
    t.ok("Shield off: untouched", r.get("ads") == 5, r)
    sv.quit()
    start(paused="127.0.0.1")
    r = counts("127.0.0.1")
    t.ok("Shield paused on the site: untouched", r.get("ads") == 5, r)
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
