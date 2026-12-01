#!/usr/bin/env python3
"""A page's file input asks for a file, in a hidden probe (#1899).

Build first (`./build.sh`), then `python3 Tests/file_chooser.py` from a
worktree. It uses the split suite's harness: started hidden, in a world of
its own, everything removed afterwards. No window is made or shown, and no
open panel either: a test run answers a page's file chooser as cancelled
and notes that it was asked (Dialogs.askedInTest), which is what is read.

Each page is clicked for real (the bench's `tap`, a trusted click):
  /plain   the input itself
  /button  a button calling click() on a hidden input, as most upload
           buttons do (Apple's among them)
  /label   a label for a hidden input
  /picker  a button calling showPicker()
and, as a control, /script calls click() with no click at all, which
WebKit refuses: nothing asked.
"""
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import threading

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("file-chooser")

PAGES = {
    "/plain": "<input type=file id=go style='display:block;width:300px;height:60px'>",
    "/button": "<input type=file id=f style='display:none'><button id=go style='width:300px;height:60px' onclick=\"document.getElementById('f').click()\">Upload</button>",
    "/label": "<input type=file id=f hidden><label id=go for=f style='display:block;width:300px;height:60px;background:#eee'>Upload</label>",
    "/picker": "<input type=file id=f style='display:none'><button id=go style='width:300px;height:60px' onclick=\"document.getElementById('f').showPicker()\">Upload</button>",
    "/script": "<input type=file id=f style='display:none'><script>setTimeout(function(){ document.getElementById('f').click() }, 300)</script>",
}


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        body = ("<!doctype html><title>upload</title><body style='margin:40px'>" + PAGES.get(self.path, "") ).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a): pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{srv.server_port}"


def asked():
    return [d for d in sv.cmd({"do": "probe"}).get("dialogs", []) if d.startswith("Choose a file")]


t = sv.T()
try:
    sv.setup(); sv.launch()
    for path in ["/plain", "/button", "/label", "/picker"]:
        tab = sv.sp("open", url=BASE + path)["resultID"]; time.sleep(1.5)
        sv.sp("select", id=tab); time.sleep(0.5)
        before = len(asked())
        tapped = sv.cmd({"do": "tap", "id": tab, "selector": "#go"}); time.sleep(1.2)
        now = asked()
        t.ok(f"{path}: a click asks for a file", len(now) == before + 1, (tapped, now))
    before = len(asked())
    tab = sv.sp("open", url=BASE + "/script")["resultID"]; time.sleep(1.5)
    sv.sp("select", id=tab); time.sleep(1)
    t.ok("/script: no click, nothing asked", len(asked()) == before, asked())
finally:
    sv.finish()
    srv.shutdown()
t.done()
sys.exit(1 if t.failed else 0)
