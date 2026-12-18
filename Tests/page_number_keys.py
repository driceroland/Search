#!/usr/bin/env python3
"""⌘1–⌘9 and ⌘0 go to the page first, as in Safari and Chrome: a drawing
app that zooms to 100% on ⌘1 and fits the artwork on ⌘0 (Photoshop and
Adobe Express on the web) keeps them, and a page that leaves them unused
still has ⌘1 pick the first tab and ⌘0 put the zoom back.

Build first (`./build.sh`), then `python3 Tests/page_number_keys.py`. It uses
the split suite's harness: started hidden in a world of its own, no window
shown, everything removed afterwards.
"""
import http.server
import sys
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("page-number-keys")
t = sv.T()

SCRIPT = """<script>
window.keys = [];
document.addEventListener('keydown', function (e) {
  if (!e.metaKey) return;
  window.keys.push(e.key);
  if (%s && (e.key === '1' || e.key === '0')) e.preventDefault();
});
</script>"""
PAGES = {
    "/first": b"<!doctype html><title>first</title><p>first",
    "/draw": ("<!doctype html><title>draw</title><p>a drawing app" + SCRIPT % "true").encode(),
    "/plain": ("<!doctype html><title>plain</title><p>a page that keeps nothing" + SCRIPT % "false").encode(),
}


class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        body = PAGES.get(self.path, b"")
        self.send_response(200); self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)

    def log_message(self, *a): pass


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
threading.Thread(target=server.serve_forever, daemon=True).start()
BASE = f"http://localhost:{server.server_port}"


def press(code, chars, cmd=True):
    sv.cmd({"do": "press", "code": code, "chars": chars, "mods": ["cmd"] if cmd else []})


def active():
    return sv.cmd({"do": "press", "code": 63, "chars": ""}).get("active", "")  # fn: presses nothing


def focus(tab):
    """The tab in front and its page with the keys, its log emptied."""
    sv.sp("select", id=tab); time.sleep(0.6)
    sv.cmd({"do": "key", "id": tab, "text": "z"}); time.sleep(0.3)
    sv.cmd({"do": "eval", "id": tab, "js": "window.keys = []; 1"})


def zoom(tab, **f):
    return sv.cmd({"do": "magnify", "id": tab, **f}).get("zoom")


try:
    sv.setup(sidebar=True)
    sv.launch()
    first = sv.sp("open", url=BASE + "/first")["resultID"]; time.sleep(1)
    draw = sv.sp("open", url=BASE + "/draw")["resultID"]; time.sleep(1)
    plain = sv.sp("open", url=BASE + "/plain")["resultID"]; time.sleep(1.5)

    for tab, name, keeps in ((draw, "a page that takes ⌘1 and ⌘0", True), (plain, "a page that leaves them", False)):
        focus(tab)
        press(18, "1"); time.sleep(0.8)
        keys = sv.ev(tab, "JSON.stringify(window.keys)")
        t.ok(f"{name}: the page saw ⌘1", keys == '["1"]', f"page={keys}")
        now = active()
        if keeps:
            t.ok(f"{name}: ⌘1 stays on its tab", tab.startswith(now), f"active={now}")
        else:
            # The first tab of the row, whichever it is (a fresh world may
            # start with a tab of its own before ours).
            top = sv.order(sv.sp("state"))[0]
            t.ok(f"{name}: ⌘1 goes to the first tab", now and top.lower().startswith(now) and not tab.startswith(now),
                 f"active={now} first={top} tabs={sv.order(sv.sp('state'))}")

        focus(tab)
        zoom(tab, zoom=1.5); time.sleep(0.3)
        press(29, "0"); time.sleep(0.8)
        keys = sv.ev(tab, "JSON.stringify(window.keys)")
        z = zoom(tab)
        t.ok(f"{name}: the page saw ⌘0", keys == '["0"]', f"page={keys}")
        if keeps:
            t.ok(f"{name}: ⌘0 leaves the zoom", abs((z or 0) - 1.5) < 0.01, f"zoom={z}")
        else:
            t.ok(f"{name}: ⌘0 puts the zoom back", abs((z or 0) - 1.0) < 0.01, f"zoom={z}")
        zoom(tab, reset=True)
    sv.finish()
finally:
    t.done(); sv.finish(); server.shutdown()
sys.exit(1 if t.failed else 0)
