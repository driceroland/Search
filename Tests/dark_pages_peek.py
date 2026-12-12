#!/usr/bin/env python3
"""Darken pages that stay light, on a site's first page in a peek or a
small window (#2368), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/dark_pages_peek.py`. It uses
the split suite's harness: started hidden, in a world of its own, everything
removed afterwards. Two hosts stand in for two sites: the tab in front is on
localhost, and the page opened apart on 127.0.0.1, a site not seen yet.

A tab's page on a site not known yet is looked at as it is drawn, and
darkened if light. The peek's and a small window's pages are no tab of the
row's, and were never looked at: the site's first page there stayed light,
until a tab had looked at the site.
"""
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("dark-pages-peek")

LIGHT_PAGE = ("<!doctype html><title>light</title><style>body{background:#fff;color:#222;font:15px -apple-system}</style>"
              "<h2>A light site</h2><p>Text with a <a href=#>link</a>.</p>").encode()


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(LIGHT_PAGE)))
        self.end_headers()
        self.wfile.write(LIGHT_PAGE)

    def log_message(self, *a):
        pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
HOME = f"http://localhost:{srv.server_port}/home"
APART = f"http://127.0.0.1:{srv.server_port}/apart"


def start(**prefs):
    sv.setup(**prefs)
    subprocess.run(["defaults", "write", sv.SUITE, "look", "-string", "dark"])
    sv.launch()
    sv.cmd({"do": "ui", "dusk": True})
    time.sleep(0.5)


def until(read, ok, within=8):
    end = time.time() + within
    r = read()
    while time.time() < end and not ok(r):
        time.sleep(0.25)
        r = read()
    return r


def main():
    t = sv.T()
    try:
        # The peek: shift-click's panel over the tab in front.
        start()
        home = sv.cmd({"do": "open", "url": HOME})["id"]
        sv.cmd({"do": "wait", "id": home})
        time.sleep(1)
        sv.cmd({"do": "peek", "url": APART})
        r = until(lambda: sv.cmd({"do": "peek", "dusk": True}), lambda r: r["dusked"])
        t.ok("peek: a light site not seen yet is looked at", r["duskNative"] == "light", r)
        t.ok("peek: and darkened on its first page there", r["dusked"], r)
        sv.cmd({"do": "peek", "url": "close"})
        time.sleep(0.5)
        # Seen now: a tab on the site is darkened from its first frame, as before.
        again = sv.cmd({"do": "open", "url": APART})["id"]
        sv.cmd({"do": "wait", "id": again})
        time.sleep(1)
        row = next(x for x in sv.cmd({"do": "tabs"})["tabs"] if x["id"] == again)
        t.ok("peek: what it saw is kept, a tab on the site after it is darkened", row["dusked"], row)
        sv.quit()

        # A small window: a link from another app, with small windows on.
        start(**{"links.little": True})
        sv.cmd({"do": "windows", "action": "link", "url": APART})
        r = until(lambda: sv.cmd({"do": "little", "what": "look"}),
                  lambda r: r.get("littlesDusked") and r["littlesDusked"][-1])
        t.ok("small window: the link's page is there", APART in r.get("littles", []), r.get("littles"))
        t.ok("small window: a light site not seen yet is looked at", (r.get("littlesSeen") or [""])[-1] == "light", r.get("littlesSeen"))
        t.ok("small window: and darkened on its first page there", bool(r.get("littlesDusked")) and r["littlesDusked"][-1], r.get("littlesDusked"))
    finally:
        t.done()
        sv.finish()
        srv.shutdown()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
