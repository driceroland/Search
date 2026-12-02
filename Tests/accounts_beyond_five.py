#!/usr/bin/env python3
"""Every account kept for a site hangs under its sign-in box (#1525).

Build first (`./build.sh`), then `python3 Tests/accounts_beyond_five.py`. A
hidden probe, the split suite's harness: no window made or shown.

The list under the box stopped at the first five of Search's own accounts
(and five of the Passwords app's, and five codes), so a sixth kept for the
site could never be picked, though the list has scrolled since #1215. Seven
made-up accounts are kept for a local sign-in page, under this test world's
own label ("Search (sec-many-<checkout>)"), and all seven must be offered.
Only that label's items are added, and every one is removed at the end.
"""
import subprocess
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("sec-many")
LABEL = f"Search ({sv.W})"  # Vault's label in this world
PORT = 8798
USERS = [f"user{n}@example.org" for n in range(1, 8)]

LOGIN = """<!doctype html><title>sign in</title>
<form id="f" action="/done" method="post">
<input id="user" name="email" type="email" autocomplete="username">
<input id="pass" name="password" type="password" autocomplete="current-password">
<button type="submit">Sign in</button></form>"""


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        body = LOGIN.encode()
        self.send_response(200); self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)

    def log_message(self, *a): pass


def sweep():
    """This world's own items, by label, until none is left. Nothing else in
    the login keychain is touched."""
    for _ in range(100):
        r = subprocess.run(["security", "delete-internet-password", "-l", LABEL], capture_output=True, text=True)
        if r.returncode == 44: return
        if r.returncode != 0: sys.exit(f"sweep: couldn't remove {LABEL!r}: {r.stderr.strip()}")
    sys.exit(f"sweep: more than 100 items under {LABEL!r}")


def offered(tab, box="user"):
    sv.ev(tab, "document.activeElement && document.activeElement.blur(); true"); time.sleep(0.4)
    sv.ev(tab, f"document.getElementById('{box}').focus(); true")
    for _ in range(20):
        r = sv.cmd({"do": "accounts"})
        if r.get("shown"): return r
        time.sleep(0.15)
    return sv.cmd({"do": "accounts"})


def main():
    t = sv.T()
    srv = ThreadingHTTPServer(("127.0.0.1", PORT), H)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    try:
        sweep()
        # Kept from the page itself, sent in the clear: what an http page is offered.
        for user in USERS:
            subprocess.run(["security", "add-internet-password", "-l", LABEL, "-s", "localhost", "-a", user,
                            "-w", "made-up", "-r", "http", "-t", "form"], check=True, capture_output=True)
        sv.setup(); sv.launch()

        a = sv.sp("open", url=f"http://localhost:{PORT}/login")["resultID"]
        sv.sp("select", id=a); time.sleep(1.2)
        r = offered(a)
        rows = sorted(x.get("login") for x in r.get("rows", []) if "login" in x)
        t.ok("seven accounts kept for the site: all seven under its box", rows == USERS, r)
    finally:
        try:
            sweep()
            left = subprocess.run(["security", "find-internet-password", "-l", LABEL], capture_output=True).returncode
            t.ok("this world's made-up items removed from the keychain", left == 44, left)
        except SystemExit as e:
            t.ok("this world's made-up items removed from the keychain", False, e)
        srv.shutdown(); srv.server_close()
        t.done(); sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
