#!/usr/bin/env python3
"""A downloaded file says Search downloaded it, and where from (#1731).

Build first (`./build.sh`), then `python3 Tests/download_quarantine.py`. It
uses the split suite's harness: started hidden in a world of its own, no
window shown or brought forward, everything removed afterwards.

WebKit marks a download for macOS to check when it is first opened, but
with no app's name in the mark and as a sandboxed app's file: opening a
.dmg from Search, macOS said it was "created by the app (null)", and Get
Info had no Where from. Now the mark says Search and a web download, as
macOS's own record of it shows, and the address is the file's Where from.
A private tab's file is marked the same, with no address.
"""
import glob
import os
import plistlib
import sqlite3
import subprocess
import sys
import time
from http.server import BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("download-quarantine")

EVENTS = os.path.expanduser("~/Library/Preferences/com.apple.LaunchServices.QuarantineEventsV2")


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/attachment":
            data = b"file contents"
            self.send_response(200)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Content-Disposition", 'attachment; filename="c.bin"')
            self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)
            return
        data = (b"<!doctype html><title>app</title>"
                b"<a id=dl href='/attachment' style='display:block;font-size:30px;line-height:60px'>download</a>")
        self.send_response(200); self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)

    def log_message(self, *args):
        pass


sv.srv.RequestHandlerClass = H


def xattr(file, name):
    out = subprocess.run(["xattr", "-px", name, file], capture_output=True, text=True)
    return bytes.fromhex(out.stdout.replace(" ", "").replace("\n", "")) if out.returncode == 0 else None


def mark(file):
    """The mark's kind (the event's type: 0 is a web download) and the app
    it names, from macOS's record of it, found by the mark's event id: the
    mark itself leaves the name out either way."""
    raw = xattr(file, "com.apple.quarantine")
    if raw is None:
        return None
    event = raw.decode().split(";")[3] if raw.count(b";") >= 3 else ""
    row = None
    if event:
        with sqlite3.connect(f"file:{EVENTS}?mode=ro", uri=True) as db:
            row = db.execute("select LSQuarantineTypeNumber, LSQuarantineAgentName from LSQuarantineEvent"
                             " where LSQuarantineEventIdentifier = ?", (event,)).fetchone()
    return {"flags": raw.decode().split(";")[0], "type": row[0] if row else None, "agent": row[1] if row else None}


def where_from(file):
    raw = xattr(file, "com.apple.metadata:kMDItemWhereFroms")
    return plistlib.loads(raw) if raw else None


def download(tab):
    before = set(glob.glob(f"{sv.SUPPORT}/Downloads/*"))
    sv.sp("select", id=tab); time.sleep(0.4)
    sv.cmd({"do": "tap", "id": tab, "selector": "#dl"}); time.sleep(2.5)
    new = sorted(set(glob.glob(f"{sv.SUPPORT}/Downloads/*")) - before)
    return new[0] if len(new) == 1 else None


def main():
    t = sv.T()
    try:
        sv.setup(sidebar=True)
        sv.launch()
        file = download(sv.page("app"))
        t.ok("a download lands in Downloads", file is not None)
        if file:
            m = mark(file)
            t.ok("it is marked for macOS to check", m is not None, m)
            t.ok("the mark names Search", m and m["agent"] == "Search", m)
            t.ok("as a web download, not a sandboxed app's file", m and m["type"] == 0, m)
            t.ok("Where from is the address it came from", where_from(file) == [f"{sv.BASE}/attachment"], where_from(file))

        shy = sv.cmd({"do": "open", "url": f"{sv.BASE}/app", "private": True})["id"]; time.sleep(1)
        file = download(shy)
        t.ok("private: a download lands in Downloads", file is not None)
        if file:
            m = mark(file)
            t.ok("private: the mark names Search, a web download", m and m["agent"] == "Search" and m["type"] == 0, m)
            t.ok("private: no Where from", where_from(file) is None, where_from(file))
    finally:
        sv.finish()
        t.done()
    return 1 if t.failed else 0


if __name__ == "__main__":
    sys.exit(main())
