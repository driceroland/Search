"""Settings › Browsing › Pages › Highlight only the words you select
(SnugSelection.swift, #2849), in the real app.

Build first (`./build.sh`), then `python3 Tests/snug_selection.py [SHOTS_DIR]`.
It uses the split suite's harness: started hidden, in a world of its own,
everything removed afterwards. What is painted, and what is left to WebKit,
is Tests/SearchTests/SnugSelectionTests.swift's; this is the wiring: the
switch and the pages it reaches, frames, Dark pages and Find beside it.
"""
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.W = "snug-selection"
sv.SUPPORT = f"{sv.HOME}/Library/Application Support/Search ({sv.W})"
sv.SUITE = f"com.officecommun.search.test.{sv.W}"
sv.SOCK = f"{sv.SUPPORT}/bench.sock"
SHOTS = sys.argv[1] if len(sys.argv) > 1 else None

LIST = ("<style>body{background:#fff;color:#222;font:15px/22px -apple-system;margin:24px}</style>"
        "<p id=a>Here is a random set of bullet points:</p><ul><li>Check server logs</li>"
        "<li>Update local dependencies</li><li id=b>Clear browser cache</li></ul>")


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        page = LIST + ("<iframe id=f src=/list width=400 height=200></iframe>" if self.path == "/framed" else "")
        body = f"<!doctype html><title>list</title>{page}".encode()
        self.send_response(200); self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)

    def log_message(self, *a): pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"http://localhost:{srv.server_port}"

t = sv.T()


def open_(path):
    id = sv.cmd({"do": "open", "url": BASE + path})["id"]
    sv.cmd({"do": "wait", "id": id}); time.sleep(0.6)
    return id
def own(id, js): return sv.cmd({"do": "eval", "id": id, "js": js, "world": "search"}).get("value")
def select(id, doc="document"):
    own(id, f"(d => d.getSelection().setBaseAndExtent(d.getElementById('a').firstChild, 0, d.getElementById('b').firstChild, 5))({doc}); 0")
    time.sleep(0.4)
def words(id, win="window"):
    """How many characters are highlighted, or None in a page without it."""
    return own(id, f"(w => w.CSS.highlights.has('search-selection') ? ['search-selection', 'search-selection-quiet']"
                   f".flatMap(n => [...w.CSS.highlights.get(n)]).map(r => String(r).length).reduce((a, b) => a + b, 0) : null)({win})")
def switch(on): sv.cmd({"do": "settings", "set": "pages.snugSelection", "value": on}); time.sleep(0.6)
def shot(id, name):
    if SHOTS: sv.cmd({"do": "shot", "id": id, "path": f"{SHOTS}/{name}.png", "width": 520})


try:
    sv.setup()
    subprocess.run(["defaults", "write", sv.SUITE, "look", "-string", "dark"])
    sv.launch()
    if SHOTS: Path(SHOTS).mkdir(parents=True, exist_ok=True)

    up = open_("/list")
    select(up)
    t.ok("off by default: a page gets nothing of it", own(up, "typeof globalThis.__searchSnug") == "undefined" and words(up) is None, words(up))

    switch(True)
    t.ok("turned on: a selection already there is taken up, without a reload", (words(up) or 0) > 40, words(up))
    framed = open_("/framed")
    select(framed)
    t.ok("a page opened with it on has it", (words(framed) or 0) > 40, words(framed))
    FRAME = "document.getElementById('f').contentWindow"
    select(framed, FRAME + ".document")
    t.ok("…and so does a frame in it", (words(framed, FRAME) or 0) > 40, words(framed, FRAME))
    shot(up, "list")

    # Find selects the match it is on: its orange stays on top.
    sv.cmd({"do": "select", "id": up}); time.sleep(0.4)
    sv.cmd({"do": "find", "text": "server"}); time.sleep(0.6)
    order = own(up, "['search-find-current', 'search-selection-quiet', 'search-selection'].map(n => CSS.highlights.get(n)).map(h => h ? h.priority : null)")
    t.ok("Find's match is painted above the selection it makes", order == [1, -1, -1], order)
    shot(up, "find")
    sv.cmd({"do": "find", "text": ""}); time.sleep(0.4)

    # Dark pages twins every sheet of a page but Search's own.
    twins = "(window.__officeDusk ? window.__officeDusk.state().colours || {} : {}).sheets ?? null"
    sv.cmd({"do": "ui", "dusk": True}); time.sleep(1.2)
    dark = open_("/list")
    before = own(dark, twins)
    select(dark); time.sleep(1.5)
    t.ok("on a page Dark pages darkens, the words are highlighted", (words(dark) or 0) > 40, words(dark))
    t.ok("…and it makes no dark twin of the sheet", before is not None and own(dark, twins) == before, (before, own(dark, twins)))
    shot(dark, "list-dark")
    sv.cmd({"do": "ui", "dusk": False}); time.sleep(0.6)

    switch(False)
    t.ok("turned off: let go at once", words(up) == 0 and own(up, "document.adoptedStyleSheets.every(s => !s.__searchOwn || s.disabled)"), words(up))
    after = open_("/list")
    select(after)
    t.ok("…and a new page gets nothing of it", words(after) is None, words(after))
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
