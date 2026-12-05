#!/usr/bin/env python3
"""Always allow a site to open an app (#909, idea 567), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/open_app_always.py`.

The Open "app"? question has a box, Always allow <site> to open <app>.
Ticked, that site opens that app from then on without asking; any other
site, or another app, is still asked. Here the allowed pair is written
before launch, as a tick would leave it: 127.0.0.1 may open System
Settings (x-apple.systempreferences:, there on every Mac). localhost is the
same server under another site, and is still asked.

A test run opens no other app: it says what it would have done (the
probe's `handedOff`): "allowed" (opened without the question), "asked"
(the question), "no app" or "ignored". Nothing is clicked on screen: `tap`
sends the click to the hidden view.
"""
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("open-app-always")
t = sv.T()

SCHEME = "x-apple.systempreferences"
LINK = f"{SCHEME}:com.apple.preference.security"
APP = "com.apple.systempreferences"
_served = sv.H.do_GET


def _get(self):
    path, _, _ = self.path.partition("?")
    if path == "/own":
        # The page's own button, clicked: asked, or allowed.
        body = ("<!doctype html><meta charset=utf-8><style>body{margin:0}button{width:400px;height:200px}</style>"
                f"<button id=go onclick=\"location.href = {LINK!r}\">Open</button>")
    elif path == "/call":
        # Another app for the same site: still asked.
        body = ("<!doctype html><meta charset=utf-8><style>body{margin:0}button{width:400px;height:200px}</style>"
                "<button id=go onclick=\"location.href = 'facetime:'\">Call</button>")
    else:
        return _served(self)
    data = body.encode()
    self.send_response(200); self.send_header("Content-Type", "text/html; charset=utf-8")
    self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)


sv.H.do_GET = _get


def handed(): return sv.cmd({"do": "probe"})["handedOff"]


def run(url, wait=1.5):
    before = len(handed())
    page = sv.cmd({"do": "open", "url": url}); time.sleep(2)
    sv.cmd({"do": "tap", "id": page["id"], "selector": "#go"})
    time.sleep(wait)
    return handed()[before:]


try:
    sv.setup()
    subprocess.run(["defaults", "write", sv.SUITE, "privacy.appSites", "-dict",
                    "127.0.0.1", f"<array><string>{APP}</string></array>"], check=True)
    sv.launch()
    got = run(f"{sv.BASE}/own")
    t.ok("the allowed site opens the allowed app without asking", got == [f"{SCHEME}: allowed"], got)
    other = f"http://localhost:{sv.srv.server_port}/own"
    got = run(other)
    t.ok("another site, the same app: still asked", got == [f"{SCHEME}: asked"], got)
    got = run(f"{sv.BASE}/call")
    t.ok("the allowed site, another app: still asked", got in (["facetime: asked"], ["facetime: no app"]), got)
finally:
    sv.finish()
t.done()
sys.exit(1 if t.failed else 0)
