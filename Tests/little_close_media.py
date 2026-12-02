#!/usr/bin/env python3
"""A small window closed takes its page with it (idea 1587): a video
playing in a small window kept playing after the window was closed with
its button. In a hidden probe, with no sound: the page's own clock stands
in for the video, calling home every quarter second, and nothing of it may
call after the window is closed, nor the page load again behind it.

Build first (`./build.sh`), then `python3 Tests/little_close_media.py`.
Started hidden in a world of its own; the small window is made without
being shown; everything is removed afterwards.
"""
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler
from pathlib import Path
from urllib.parse import urlparse

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("little-media")

ticks = []   # (time, page load)
loads = []   # times /play was served
lock = threading.Lock()


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        path = urlparse(self.path).path
        if path == "/tick":
            with lock:
                ticks.append((time.time(), self.path))
            body = b"ok"
        elif path == "/play":
            with lock:
                loads.append(time.time())
            body = (b"<!doctype html><meta charset=utf-8><title>play</title><h1>play</h1><script>"
                    b"var id = Math.random().toString(36).slice(2);"
                    b"setInterval(function () { fetch('/tick?' + id).catch(function () {}) }, 250)"
                    b"</script>")
        else:
            body = b"<!doctype html><title>x</title>"
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


sv.srv.RequestHandlerClass = H


def littles():
    return sv.cmd({"do": "little", "what": "state"})["littles"]


def main():
    t = sv.T()
    try:
        sv.setup(); sv.launch()
        sv.cmd({"do": "little", "what": f"{sv.BASE}/play"}); time.sleep(3)
        with lock:
            playing = len(ticks)
        t.ok("the small window's page plays", playing > 0 and len(loads) == 1, (playing, len(loads)))
        sv.cmd({"do": "little", "what": "close"})
        closed = time.time()
        time.sleep(5)
        t.ok("the small window is gone", littles() == [], littles())
        with lock:
            after = [p for (w, p) in ticks if w > closed + 0.3]
            again = [w for w in loads if w > closed]
        t.ok("nothing of its page runs after it closed", after == [], after[:5])
        t.ok("its page isn't loaded again behind it", again == [], len(again))
    finally:
        t.done(); sv.finish()
    return 1 if t.failed else 0


if __name__ == "__main__":
    sys.exit(main())
