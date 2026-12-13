#!/usr/bin/env python3
"""Open Passwords App under a sign-in box, in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/apple_open_passwords.py`. A
world of its own (split_view.py's harness), started hidden, nothing shown.

Once paired with Apple's helper, the list under a sign-in box ends with Open
Passwords App, as under Apple's own extension, and a site with no account
kept gets that row alone. A test run never pairs with Apple's helper (macOS
runs it only for a browser Apple has entitled), so the list is put up as the
helper's answer would put it (bench `appleoffer open`), under the page's own
box. Checked: the rows, the row picked taking the list down, and pictures of
both lists, written to a folder of their own and printed at the end.
"""
import json
import sys
import tempfile
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("apple-open")
OUT = tempfile.mkdtemp(prefix="search-apple-open-")

LOGIN = """<!doctype html><title>Sign in</title>
<style>
  body { font: 15px -apple-system, sans-serif; margin: 0; background: #f5f5f7; color: #1d1d1f; }
  main { width: 340px; margin: 90px auto; background: #fff; border-radius: 12px; padding: 28px 32px;
         box-shadow: 0 1px 3px rgba(0,0,0,.08); }
  h1 { font-size: 21px; margin: 0 0 18px; }
  label { display: block; font-size: 13px; color: #6e6e73; margin: 12px 0 4px; }
  input { width: 100%; box-sizing: border-box; font: inherit; padding: 8px 10px; border: 1px solid #d2d2d7;
          border-radius: 8px; }
  button { margin-top: 18px; width: 100%; font: inherit; padding: 9px; border: 0; border-radius: 8px;
           background: #0071e3; color: #fff; }
</style>
<main><h1>Sign in to Example</h1>
<form action="/session" method="post">
<label for="user">Email</label><input id="user" name="email" type="email" autocomplete="username">
<label for="pass">Password</label><input id="pass" name="password" type="password" autocomplete="current-password">
<button type="submit">Sign in</button></form></main>"""


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        body = LOGIN.encode()
        self.send_response(200); self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)

    def log_message(self, *a): pass


def box(tab, id):
    """Where the box is, in the page's points, as the form script says it."""
    r = json.loads(sv.ev(tab, f"JSON.stringify(document.getElementById('{id}').getBoundingClientRect())"))
    return [r["x"], r["y"], r["width"], r["height"]]


def picture(name):
    path = f"{OUT}/{name}.png"
    sv.cmd({"do": "picture", "path": path, "page": False})
    return path


def main():
    t = sv.T()
    srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    try:
        sv.setup()
        sv.launch()
        tab = sv.sp("open", url=f"http://localhost:{srv.server_port}/login")["resultID"]
        sv.sp("select", id=tab); time.sleep(1.2)
        sv.ev(tab, "document.getElementById('user').focus(); true")
        spot = box(tab, "user")
        sv.cmd({"do": "pages", "on": True}); time.sleep(1)
        # The box with nothing under it, as a site with nothing kept was
        # before: the helper answered with no account, and no list came up.
        r = sv.cmd({"do": "appleoffer"})
        t.ok("nothing under the box to begin with", not r.get("shown"), r)
        before = picture("nothing-under-the-box")

        # Nothing kept for the site: the row alone.
        r = sv.cmd({"do": "appleoffer", "open": "example.com", "spot": spot})
        t.ok("the row comes up alone", r.get("shown") and r.get("open"), r)
        t.ok("alone, no offer beside it", r.get("row") == "", r)
        alone = picture("open-passwords-alone")

        # Accounts kept for the site: the row at their foot.
        r = sv.cmd({"do": "appleoffer", "open": "example.com", "spot": spot,
                    "names": ["ada@example.com", "grace@example.com"]})
        t.ok("the row at the foot of the accounts", r.get("shown") and r.get("open"), r)
        foot = picture("open-passwords-under-accounts")

        # Picked: the list goes. Search asks the helper (not paired in a
        # test run, so it isn't told) and brings nothing up itself here.
        r = sv.cmd({"do": "appleoffer", "pick": True})
        t.ok("picked, the list goes", not r.get("shown"), r)

        # Within its first half second the list takes no click, as every
        # row of it: a click already on its way is not a choice.
        sv.cmd({"do": "appleoffer", "open": "example.com", "spot": spot, "age": 0})
        r = sv.cmd({"do": "appleoffer", "pick": True})
        t.ok("a click in the first half second is refused", r.get("shown") and r.get("open"), r)

        sv.cmd({"do": "pages", "on": False})
        print("pictures:", before, alone, foot, sep="\n  ")
    finally:
        srv.shutdown()
        sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
