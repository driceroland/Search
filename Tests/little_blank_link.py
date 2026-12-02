#!/usr/bin/env python3
"""A target="_blank" link in a small window goes on in that small window,
not another one a step down from it: a few clicks from github.com to a
project's site to its source made a stack of small windows. Back returns
to the page it came from. A window the page opens from a script still
gets a small window of its own (see little_window_close.py). In a hidden
probe.

Build first (`./build.sh`), then `python3 Tests/little_blank_link.py`.
"""
import sys
import time
from http.server import BaseHTTPRequestHandler
from pathlib import Path
from urllib.parse import urlparse

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("little-blank")


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        path = urlparse(self.path).path
        if path == "/first":
            body = ("<a id=out href='/second' target=_blank>second</a>"
                    "<button id=script onclick=\"popup=window.open('/child')\">script</button>")
        elif path == "/second":
            body = "<a id=out href='/third' target=_blank rel=noopener>third</a>"
        else:
            body = f"<h1>{path}</h1>"
        data = f"<!doctype html><meta charset=utf-8><title>{path}</title>{body}".encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *a):
        pass


sv.srv.RequestHandlerClass = H


def littles():
    return [urlparse(u).path for u in sv.cmd({"do": "little", "what": "state"})["littles"]]


def tap(selector, wait=1.5):
    sv.cmd({"do": "tap", "selector": selector, "little": True}); time.sleep(wait)


def until(check, seconds=5):
    end = time.time() + seconds
    while time.time() < end:
        if check():
            return True
        time.sleep(0.2)
    return check()


def main():
    t = sv.T()
    try:
        sv.setup(**{"tabs.popupWindows": False}); sv.launch()
        tabs_before = len(sv.cmd({"do": "tabs"})["tabs"])
        sv.cmd({"do": "little", "what": f"{sv.BASE}/first"}); time.sleep(1.5)
        t.ok("a small window holds the first page", littles() == ["/first"], littles())

        tap("#out")
        t.ok("a target=_blank link: on in the same small window",
             until(lambda: littles() == ["/second"]), littles())
        tap("#out")
        t.ok("again, with rel=noopener: still one small window",
             until(lambda: littles() == ["/third"]), littles())
        t.ok("no tab in the row", len(sv.cmd({"do": "tabs"})["tabs"]) == tabs_before)

        sv.cmd({"do": "eval", "js": "history.go(-2)", "little": True})
        t.ok("back returns to the first page", until(lambda: littles() == ["/first"]), littles())

        # A window the page opens from a script keeps its opener: its own small window.
        tap("#script")
        t.ok("window.open from a script: a small window of its own", len(littles()) == 2, littles())
        sv.cmd({"do": "little", "what": "close"}); time.sleep(0.5)
    finally:
        t.done(); sv.finish()
    return 1 if t.failed else 0


if __name__ == "__main__":
    sys.exit(main())
