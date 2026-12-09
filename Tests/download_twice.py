#!/usr/bin/env python3
"""Warn before downloading the same file again (idea 512, #829), in a hidden
probe.

Build first (`./build.sh`), then `python3 Tests/download_twice.py`. A local
server sends a file slowly, as an attachment. Its link is followed twice
while it comes in, then again once it is in Downloads, with each of the
question's answers (given through ./bench, a test run showing no dialog),
then with Settings' switch off. The probe's Downloads folder is read back.
Nothing is drawn, nothing is brought forward.
"""
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("download-twice")

SIZE = 2 * 1024 * 1024
BODY = bytes((i * 13) & 0xFF for i in range(SIZE))
CHUNK = 64 * 1024
ASKED = []
LOCK = threading.Lock()


class Slow(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/page":
            body = b"<!doctype html><title>page</title><a id=a href='/report.zip'>report</a>"
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if path != "/report.zip":
            self.send_error(404)
            return
        with LOCK:
            ASKED.append(path)
        self.send_response(200)
        self.send_header("Content-Type", "application/zip")
        self.send_header("Content-Disposition", 'attachment; filename="report.zip"')
        self.send_header("Content-Length", str(SIZE))
        self.end_headers()
        try:
            for at in range(0, SIZE, CHUNK):
                self.wfile.write(BODY[at:at + CHUNK])
                time.sleep(0.05)  # about 1.6 s in all
        except (BrokenPipeError, ConnectionResetError, OSError):
            return

    def log_message(self, *a):
        pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), Slow)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{srv.server_port}"


def rows(**kw):
    return sv.cmd({"do": "downloads-rows", **kw})


def zips():
    folder = Path(sv.SUPPORT) / "Downloads"
    return sorted(p.name for p in folder.iterdir() if p.suffix == ".zip") if folder.exists() else []


def settle(within=30):
    """Until the last click has reached the server and nothing is coming in."""
    end = time.time() + within
    while time.time() < end and len(ASKED) < CLICKS["n"]:
        time.sleep(0.1)
    time.sleep(0.5)
    while time.time() < end and rows()["rows"]:
        time.sleep(0.2)
    time.sleep(0.5)
    return rows()


def page():
    sv.sp("open", url=f"{BASE}/page")
    time.sleep(1)
    return sv.sp("state")["tabs"][-1]["id"]


CLICKS = {"n": 0}


def click(tid):
    CLICKS["n"] += 1
    sv.ev(tid, "document.getElementById('a').click()")


def main():
    t = sv.T()
    try:
        sv.setup(**{"downloads.ask": False})
        sv.launch()
        tid = page()

        # Twice while it comes in: one download, its row shown and lit.
        click(tid)
        time.sleep(0.6)
        click(tid)
        time.sleep(0.4)
        r = rows()
        t.ok("under way: one row, not two", len(r["rows"]) == 1, r["rows"])
        t.ok("under way: that row is lit", bool(r["rows"]) and r["rows"][0]["spotlit"], r["rows"])
        t.ok("under way: Downloads is shown", r["showing"], r)
        t.ok("under way: nothing asked", not r["asked"], r["asked"])
        r = settle()
        t.ok("under way: one file in Downloads", zips() == ["report.zip"], zips())
        t.ok("under way: no row left behind", not r["rows"], r["rows"])

        # Already here, the question cancelled: nothing more.
        rows(twice="cancel")
        click(tid)
        r = settle()
        t.ok("cancel: asked once, about this file", r["asked"] == ["Download “report.zip” again?"], r["asked"])
        t.ok("cancel: still one file, no row", zips() == ["report.zip"] and not r["rows"], (zips(), r["rows"]))

        # Show in Finder: the file shown, nothing downloaded.
        rows(twice="finder")
        click(tid)
        r = settle()
        t.ok("finder: asked again", len(r["asked"]) == 2, r["asked"])
        t.ok("finder: the file is shown", [Path(p).name for p in r["revealed"]] == ["report.zip"], r["revealed"])
        t.ok("finder: still one file", zips() == ["report.zip"], zips())

        # Download Again: a second, whole file.
        rows(twice="again")
        click(tid)
        r = settle()
        files = zips()
        t.ok("again: asked a third time", len(r["asked"]) == 3, r["asked"])
        t.ok("again: a second file", len(files) == 2, files)
        print("   sizes:", [(f, (Path(sv.SUPPORT) / "Downloads" / f).stat().st_size) for f in files])
        t.ok("again: it is whole", len(files) == 2 and all((Path(sv.SUPPORT) / "Downloads" / f).stat().st_size == SIZE for f in files), files)
        sv.quit()

        # Settings' switch off: as before, twice means twice, unasked.
        with LOCK:
            ASKED.clear()
        CLICKS["n"] = 0
        sv.setup(**{"downloads.ask": False, "downloads.twice": False})
        sv.launch()
        tid = page()
        click(tid)
        time.sleep(0.6)
        click(tid)
        time.sleep(0.4)
        r = rows()
        t.ok("off: two rows while they come in", len(r["rows"]) == 2, r["rows"])
        r = settle()
        rows(twice="cancel")
        click(tid)
        r = settle()
        t.ok("off: never asked", not r["asked"], r["asked"])
        t.ok("off: three files", len(zips()) == 3, zips())
    finally:
        t.done()
        sv.finish()
        srv.shutdown()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
