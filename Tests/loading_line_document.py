#!/usr/bin/env python3
"""The loading line ends once the page's document is in, rather than
sitting a third of the way along while the page, already there to read,
waits on a last image or tracker. Seen going back on github.com, where a
page out of the back-forward cache is loaded again.

Build first (`./build.sh`), then `python3 Tests/loading_line_document.py`.
Uses the split suite's harness: started hidden, everything removed
afterwards. Every page here comes at once but for one image that takes
five seconds: opened, gone to, and loaded again.
"""
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("loading-line-document")

HANG = 5


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith("/slow.png"):
            time.sleep(HANG)
            self.send_response(404); self.end_headers()
            return
        body = (f"<!doctype html><title>{self.path}</title>"
                f"<div style='height:6000px'>{self.path}<img src='/slow.png?{time.time()}'></div>").encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a): pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{srv.server_port}"


def line():
    shown = sv.cmd({"do": "loadingline"})["lines"]
    return shown[0] if shown else None


def loading(id):
    return sv.ev(id, "document.readyState") != "complete"


def main():
    t = sv.T()
    try:
        sv.setup(**{"fold.loadingLine": True}); sv.launch()
        id = sv.sp("open", url=f"{BASE}/first")["resultID"]; time.sleep(1)
        sv.sp("select", id=id); time.sleep(0.5)
        t.ok("first: the image still coming", loading(id))
        l = line()
        t.ok("first: the line ran to the end with the document in", l and not l["shown"] and l["fraction"] == 1, l)
        time.sleep(HANG)
        sv.ev(id, "window.scrollTo(0, 400); true"); time.sleep(0.5)
        sv.ev(id, f"location.href = '{BASE}/second'; true"); time.sleep(1)
        t.ok("second: left for it", sv.url(sv.sp("state"), id).endswith("/second"))
        l = line()
        t.ok("second: the line ran to the end with the document in", l and not l["shown"] and l["fraction"] == 1, l)
        time.sleep(HANG)
        sv.ev(id, "location.reload(); true"); time.sleep(1)
        t.ok("again: loaded again, its image still coming", loading(id))
        l = line()
        t.ok("again: the line ran to the end with the document in", l and not l["shown"] and l["fraction"] == 1, l)
    finally:
        t.done(); sv.finish(); srv.shutdown()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
