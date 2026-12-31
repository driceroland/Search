#!/usr/bin/env python3
"""A tab's icon as soon as the page names it — in a hidden probe.

Build first (`./build.sh debug`), then `python3 Tests/icon_early.py`. The
icon was asked for only once the whole page had loaded, its last picture
included, so a slow page kept a letter for seconds where Chrome already had
its icon. Now it is asked for once the document is in, if the page names
one; a page that names none is still asked for its favicon.ico once loaded.
No window is shown or brought forward, and nothing plays sound.
"""
import base64
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("icon-early")
SLOW = 3
PNG = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAHUlEQVR42mP8z8Dwn4ECwESJ5lEDRg0YNWAwGQAAWG0CHvXMz10AAAAASUVORK5CYII=")
asked = []
before = sv.H.do_GET


def get(self):
    pages = {"/named": b"<!doctype html><title>named</title><link rel=icon href=/named.png><img src=/slow.png>",
             "/plain": b"<!doctype html><title>plain</title><img src=/slow.png>"}
    if self.path in pages or self.path.endswith(".png"):
        if self.path == "/slow.png":
            time.sleep(SLOW)
        asked.append((self.path, time.time()))
        body = pages.get(self.path, PNG)
        self.send_response(200)
        self.send_header("Content-Type", "text/html" if self.path in pages else "image/png")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    elif self.path == "/favicon.ico":
        asked.append((self.path, time.time()))
        self.send_error(404)
    else:
        before(self)


sv.H.do_GET = get


def visit(host, page):
    """When each thing was asked for, in seconds from the page."""
    asked.clear()
    id = sv.cmd({"do": "open", "url": f"http://{host}:{sv.srv.server_port}{page}"})["id"]
    time.sleep(SLOW + 2)
    sv.cmd({"do": "close", "id": id})
    start = next(at for path, at in asked if path == page)
    return {path: at - start for path, at in reversed(asked)}


if __name__ == "__main__":
    t = sv.T()
    try:
        sv.setup()
        sv.launch()
        at = visit("127.0.0.1", "/named")
        t.ok("a named icon is asked for while the page still loads", at.get("/named.png", 99) < SLOW / 2, at)
        # Another host: the first one's icon stands for all its pages.
        at = visit("localhost", "/plain")
        t.ok("with none named, favicon.ico once the page is in", at.get("/favicon.ico", 0) >= SLOW, at)
    finally:
        sv.finish()
        t.done()
    sys.exit(1 if t.failed else 0)
