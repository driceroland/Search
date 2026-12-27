#!/usr/bin/env python3
"""An answer with nothing in it and no type is no file (#2874), in a hidden
probe.

Build first (`./build.sh`), then `python3 Tests/empty_answer.py`. A local
server answers a page's frames and the page itself with 204 or an empty,
untyped 200, sent `nosniff` as LinkedIn's are; the probe's Downloads folder
is read back. Files that are really sent, empty ones too, still land there.
Nothing is drawn, nothing is brought forward.
"""
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("empty-answer")
ASKED = []
ANSWERS = {
    # path: status, body, headers
    "/dtag": (204, None, {}),
    "/blank": (200, b"", {}),
    "/always": (200, b"", {}),
    "/once": (200, b"", {}),
    "/posted": (200, b"", {}),
    "/empty.dat": (200, b"", {"Content-Disposition": "attachment; filename=empty.dat"}),
    "/linked.bin": (200, b"", {"Content-Type": "application/octet-stream"}),
    "/untyped.bin": (200, b"\x00\x01\x02\x03", {}),
}


class Server(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def answer(self):
        path = self.path.split("?")[0]
        ASKED.append((self.command, path))
        self.rfile.read(int(self.headers.get("Content-Length") or 0))
        status, body, headers = ANSWERS.get(path) or (
            200, f"<!doctype html><title>{path.strip('/')}</title><p>page".encode(), {"Content-Type": "text/html"})
        if path == "/once" and ASKED.count(("GET", "/once")) > 1:
            status, body, headers = 200, b"<!doctype html><title>came</title>", {"Content-Type": "text/html"}
        self.send_response(status)
        self.send_header("X-Content-Type-Options", "nosniff")
        for name, value in headers.items():
            self.send_header(name, value)
        if body is not None:
            self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if body:
            self.wfile.write(body)

    do_GET = do_POST = answer

    def log_message(self, *a):
        pass


server = ThreadingHTTPServer(("127.0.0.1", 0), Server)
threading.Thread(target=server.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{server.server_port}"


def files():
    folder = Path(sv.SUPPORT) / "Downloads"
    return sorted(p.name for p in folder.iterdir() if not p.name.startswith(".")) if folder.exists() else []


def tab(id):
    return next(t for t in sv.cmd({"do": "tabs"})["tabs"] if t["id"] == id)


def go(id, path, wait=1.5):
    sv.cmd({"do": "go", "id": id, "url": BASE + path})
    time.sleep(wait)
    return tab(id)


def main():
    t = sv.T()
    try:
        sv.setup(**{"downloads.ask": False})
        sv.launch()
        id = sv.cmd({"do": "open", "url": f"{BASE}/home", "room": False})["id"]
        sv.cmd({"do": "select", "id": id})
        time.sleep(1.5)

        for path in ["/dtag", "/blank"]:
            sv.ev(id, f"var f = document.createElement('iframe'); f.src = '{path}'; document.body.append(f); 1")
            time.sleep(1)
            t.ok(f"a frame's {path}: asked for, and no file", ("GET", path) in ASKED and files() == [], (ASKED, files()))
        t.ok("the page is still there", tab(id)["title"] == "home" and tab(id)["failure"] == "", tab(id))

        now = go(id, "/dtag")
        t.ok("204 for the page itself: no file, the page stays", files() == [] and now["failure"] == "" and sv.ev(id, "document.title") == "home", (files(), now))
        now = go(id, "/once")
        t.ok("an empty page is asked for again, and comes", files() == [] and now["title"] == "came" and now["failure"] == "", (files(), now))
        now = go(id, "/always", 2.5)
        t.ok("one that stays empty: asked twice, then says so",
             files() == [] and ASKED.count(("GET", "/always")) == 2 and now["failure"] == "The site sent an empty page.", (files(), now, ASKED))

        go(id, "/form")
        sv.ev(id, "document.body.innerHTML = '<form method=post action=/posted><input name=a value=1></form>'; document.forms[0].submit(); 1")
        time.sleep(1.5)
        t.ok("a form's empty answer: sent once, never asked for again", [a for a in ASKED if a[1] == "/posted"] == [("POST", "/posted")] and files() == [], (ASKED, files()))

        # Files, empty or not, are files.
        go(id, "/files")
        sv.ev(id, "location.href = '/empty.dat'; 1")
        time.sleep(1.5)
        t.ok("an empty attachment is saved", files() == ["empty.dat"], files())
        sv.ev(id, "var a = document.createElement('a'); a.href = '/blank'; a.download = 'asked.txt'; document.body.append(a); a.click(); 1")
        time.sleep(1.5)
        t.ok("an empty file a download link asks for is saved", "asked.txt" in files(), files())
        sv.ev(id, "location.href = '/linked.bin'; 1")
        time.sleep(1.5)
        t.ok("an empty file with a type is saved", "linked.bin" in files(), files())
        sv.ev(id, "location.href = '/untyped.bin'; 1")
        time.sleep(1.5)
        t.ok("a file with no type but something in it is saved", "untyped.bin" in files(), files())
    finally:
        t.done()
        sv.finish()
        server.shutdown()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
