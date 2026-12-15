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
        # Import through Search so the same test build can read the
        # selected login without a macOS keychain access prompt.
        sv.setup(); sv.launch()
        seed = Path(sv.SUPPORT + "-accounts.csv")
        try:
            seed.write_text("url,username,password\n" + "".join(
                f"http://localhost:{PORT}/,{user},made-up\n" for user in USERS))
            sv.cmd({"do": "import-file", "path": str(seed)})
        finally:
            seed.unlink(missing_ok=True)

        def revisit():
            tab = sv.sp("open", url=f"http://localhost:{PORT}/login")["resultID"]
            sv.sp("select", id=tab); time.sleep(1.2)
            return tab, offered(tab)

        a, r = revisit()
        rows = sorted(x.get("login") for x in r.get("rows", []) if "login" in x)
        t.ok("seven accounts kept for the site: all seven under its box", rows == USERS, r)

        # A pick for a form the page just hid fails. Only a successful
        # fill should move that account to the front on the next visit.
        sv.cmd({"do": "accounts", "prove": False})
        order = r["drawn"]
        time.sleep(0.6)
        sv.ev(a, "document.querySelector('form').hidden = true; true")
        sv.cmd({"do": "accounts", "pick": 1}); time.sleep(0.5)
        t.ok("a hidden form stays empty", sv.ev(a, "!document.getElementById('pass').value"))
        b, after = revisit()
        t.ok("a failed fill leaves the order alone", after.get("drawn") == order, after)
        time.sleep(0.6)
        sv.cmd({"do": "accounts", "pick": 1}); time.sleep(0.5)
        t.ok("a visible form accepts the pick", sv.ev(b, "document.getElementById('user').value") == order[1])
        _, filled = revisit()
        t.ok("a successful fill puts the picked account first", filled.get("drawn", [])[:1] == [order[1]], filled)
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
