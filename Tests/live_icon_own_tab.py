#!/usr/bin/env python3
"""An icon a page changes after loading stays on its own tab (#2211, #1533),
in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/live_icon_own_tab.py`. It
uses the split suite's harness: started hidden in a world of its own,
everything removed afterwards.

Gmail draws its unread count into its icon, and every profile's Gmail is the
same address. Icons are kept by site and page, for every profile alike, and
one tab's new icon was put on every tab of the site: each profile's pinned
Gmail showed the count of whichever account had changed last. Here a local
page starts grey and swaps its icon a moment after loading, red for one
"account" and blue for the other, in two profiles' windows and then in two
tabs of one window.
"""
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402
from arc_icons import png  # noqa: E402
from sub_path_icons import bluish, reddish  # noqa: E402

sv.use("live-icon-own-tab")

COLOURS = {"grey": (128, 128, 128), "red": (220, 40, 40), "blue": (40, 90, 220)}
PAGE = """<!doctype html><title>Inbox</title><link rel=icon href='/icon/grey.png'>
<script>
var who = new URLSearchParams(location.search).get('who');
setTimeout(function () { document.querySelector('link[rel=icon]').href = '/icon/' + who + '.png'; }, 800);
</script>"""


class Mail(BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.partition("?")[0]
        if path.startswith("/icon/") and path[6:-4] in COLOURS:
            self.reply(png(COLOURS[path[6:-4]], side=32), "image/png")
        elif path == "/mail/u/0/":
            self.reply(PAGE.encode(), "text/html")
        else:
            self.send_response(404)
            self.end_headers()

    def reply(self, body, kind):
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a): pass


def icon(tab_id, window=None):
    req = {"do": "tabs", **({"window": window} if window else {})}
    for tab in sv.cmd(req).get("tabs", []):
        if tab["id"] == tab_id: return tab.get("icon", "")
    return ""


def wait(tab_id, want, window=None, tries=50):
    for _ in range(tries):
        if want(icon(tab_id, window)): break
        time.sleep(0.2)
    return icon(tab_id, window)


def open_in(url, window=None):
    req = {"do": "split", "action": "open", "url": url, **({"window": window} if window else {})}
    return sv.cmd(req)["resultID"]


def main():
    srv = ThreadingHTTPServer(("127.0.0.1", 0), Mail)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{srv.server_port}/mail/u/0/"
    t = sv.T()
    try:
        sv.setup(sidebar=True); sv.launch()

        print("— one profile's window each")
        red = open_in(base + "?who=red")
        t.ok("the first profile's tab wears its page's red", reddish(wait(red, reddish)), icon(red))
        sv.cmd({"do": "profile", "action": "new", "name": "Work"}); time.sleep(0.5)
        sv.cmd({"do": "profile", "action": "window", "name": "Work"}); time.sleep(1.2)
        n = len(sv.cmd({"do": "windows"})["windows"])
        blue = open_in(base + "?who=blue", window=n)
        t.ok("the second profile's tab wears its page's blue", bluish(wait(blue, bluish, window=n)), icon(blue, n))
        time.sleep(1.0)
        t.ok("the first profile's tab still wears its own red", reddish(icon(red)), icon(red))

        print("— two tabs of one window")
        blue2 = open_in(base + "?who=blue")
        t.ok("a second tab on the same page wears its blue", bluish(wait(blue2, bluish)), icon(blue2))
        time.sleep(1.0)
        t.ok("the red tab beside it keeps its red", reddish(icon(red)), icon(red))
        t.ok("and the other window's blue stays blue", bluish(icon(blue, n)), icon(blue, n))
    finally:
        t.done(); sv.finish(); srv.shutdown()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
