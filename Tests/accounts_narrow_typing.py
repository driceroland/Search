#!/usr/bin/env python3
"""The accounts under a sign-in's name box narrow as you type, and a password
never narrows them (#2242).

Build first (`./build.sh`), then `python3 Tests/accounts_narrow_typing.py`. A
hidden probe, the split suite's harness: no window made or shown.

Keys go to the page as real key events (bench `key`), so the page sees them
as a person's typing (isTrusted), which a WKWebView test can't send. Four
made-up accounts are kept for a local sign-in page under this test world's
own label ("Search (sec-narrow-<checkout>)"), and removed at the end.

What the name box holds narrows the rows to the accounts whose name has it
anywhere, those that start with it first; ⌫ widens them again; nothing
matching takes the list aside. In a password box, a password shown with its
eye, a name step's box the page turns into the password step, and a password
box shown in clear from the start, what is typed is never said: the bench's
`typed` stays empty, and every account stays under the box. The passwords
typed use only q, z, j and 3, which no account's name has, so a single
character getting through shows.
"""
import re
import subprocess
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("sec-narrow")
LABEL = f"Search ({sv.W})"  # Vault's label in this world
PORT = 8861
USERS = ["ana@example.org", "anna@example.org", "bob@example.org", "carl@northwind.example"]
SECRET = "qzj3qzj3"
LEAK = re.compile(r"[qzj3]")

PAGES = {
    # A name and a password, the password's eye a button that shows it.
    "/login": """<!doctype html><title>sign in</title>
<form id="f" action="/done" method="post">
<input id="user" name="email" type="email" autocomplete="username">
<input id="pass" name="password" type="password" autocomplete="current-password">
<button type="button" id="eye">Show</button>
<button type="submit">Sign in</button></form>""",
    # One box for the name step, which the page turns into the password step.
    "/step": """<!doctype html><title>sign in</title>
<form id="f" action="/done" method="post">
<input id="box" name="identifier" type="text" autocomplete="username" placeholder="Email">
<button type="submit">Next</button></form>""",
    # A password step that shows the password from the start.
    "/clear": """<!doctype html><title>sign in</title>
<form id="f" action="/done" method="post">
<input id="box" name="login_password" type="text" placeholder="Password">
<button type="submit">Sign in</button></form>""",
    # A box that looks like the name step until the first letter, when the
    # page's own handler (which runs after Search's) turns it into the
    # password: by its dots on /late-dots, by its type on /late-type.
    "/late-dots": """<!doctype html><title>sign in</title>
<form id="f" action="/done" method="post">
<input id="box" name="identifier" type="text" autocomplete="username" placeholder="Email">
<button type="submit">Next</button></form>
<script>document.getElementById('box').addEventListener('input', function () { this.style.webkitTextSecurity = 'disc'; });</script>""",
    "/late-type": """<!doctype html><title>sign in</title>
<form id="f" action="/done" method="post">
<input id="box" name="identifier" type="text" autocomplete="username" placeholder="Email">
<button type="submit">Next</button></form>
<script>document.getElementById('box').addEventListener('input', function () { this.type = 'password'; });</script>""",
}


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        body = PAGES.get(self.path.split("?")[0], "<!doctype html><title>done</title>").encode()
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


def focus(tab, box):
    sv.ev(tab, "document.activeElement && document.activeElement.blur(); true"); time.sleep(0.4)
    sv.ev(tab, f"document.getElementById('{box}').focus(); true")
    for _ in range(20):
        r = sv.cmd({"do": "accounts"})
        if r.get("shown"): return r
        time.sleep(0.15)
    return sv.cmd({"do": "accounts"})


def key(tab, text):
    sv.cmd({"do": "key", "id": tab, "text": text}); time.sleep(0.4)
    return sv.cmd({"do": "accounts"})


def backspace(tab):
    sv.cmd({"do": "key", "id": tab, "text": "\x7f", "code": 51}); time.sleep(0.4)
    return sv.cmd({"do": "accounts"})


def open_page(path):
    tab = sv.sp("open", url=f"http://localhost:{PORT}{path}")["resultID"]
    sv.sp("select", id=tab); time.sleep(1.2)
    return tab


def quiet(t, what, r):
    """Nothing of a password said: the typed text empty, every account under
    the box as before anything was typed."""
    t.ok(f"{what}: nothing said", r.get("typed", "") == "" and not LEAK.search(r.get("typed", "")), r)
    t.ok(f"{what}: every account still under the box", sorted(r.get("drawn", [])) == USERS, r)


def main():
    t = sv.T()
    srv = ThreadingHTTPServer(("127.0.0.1", PORT), H)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    try:
        sweep()
        for user in USERS:
            subprocess.run(["security", "add-internet-password", "-l", LABEL, "-s", "localhost", "-a", user,
                            "-w", "made-up", "-r", "http", "-t", "form"], check=True, capture_output=True)
        sv.setup(); sv.launch()

        # The name box narrows as you type, and widens as you take it back.
        a = open_page("/login")
        r = focus(a, "user")
        t.ok("the name box: every account", sorted(r.get("drawn", [])) == USERS, r)
        r = key(a, "an")
        t.ok("'an': ana and anna", r.get("typed") == "an" and sorted(r.get("drawn", [])) == USERS[:2], r)
        r = key(a, "n")
        t.ok("'ann': anna alone", r.get("typed") == "ann" and r.get("drawn") == ["anna@example.org"], r)
        r = backspace(a)
        t.ok("⌫: ana and anna again", r.get("typed") == "an" and sorted(r.get("drawn", [])) == USERS[:2], r)
        r = key(a, "x")
        t.ok("'anx': nothing matches, the list steps aside", r.get("shown") and r.get("drawn") == [], r)
        r = backspace(a)
        t.ok("⌫: back again", sorted(r.get("drawn", [])) == USERS[:2], r)
        backspace(a); backspace(a)
        r = key(a, "north")
        t.ok("'north': carl alone, by what follows the @", r.get("typed") == "north" and r.get("drawn") == ["carl@northwind.example"], r)
        for _ in "north": backspace(a)
        r = key(a, "wind")
        t.ok("'wind': carl again, by the middle of a word", r.get("typed") == "wind" and r.get("drawn") == ["carl@northwind.example"], r)

        # The password box: never said, never narrowed.
        r = focus(a, "pass")
        quiet(t, "the password box, before typing", r)
        quiet(t, "the password box, typed into", key(a, SECRET))
        # Its eye turned on, and more typed.
        sv.ev(a, "document.getElementById('pass').type = 'text'; true"); time.sleep(0.3)
        quiet(t, "the password shown with its eye, typed into", key(a, "qz"))
        # Out and back in, shown.
        # With no password box left on the page, whether a list comes back is
        # the sign-in's judging, not this change's: either no list, or one
        # that says nothing and keeps every account.
        r = focus(a, "pass")
        if r.get("shown"):
            quiet(t, "the shown password, the caret back in it", r)
        else:
            t.ok("the shown password, the caret back in it: no list, nothing to say", "typed" not in r, r)

        # One box: the name step, then the page turns it into the password step.
        b = open_page("/step")
        focus(b, "box")
        r = key(b, "an")
        t.ok("the name step: narrows", r.get("typed") == "an" and sorted(r.get("drawn", [])) == USERS[:2], r)
        sv.ev(b, "var x = document.getElementById('box'); x.value = ''; x.type = 'password'; true"); time.sleep(0.3)
        quiet(t, "the same box, now the password step, typed into", key(b, SECRET))
        sv.ev(b, "document.getElementById('box').type = 'text'; true"); time.sleep(0.3)
        quiet(t, "the same box, shown again, typed into", key(b, "qz"))

        # A password step shown in clear from the start.
        c = open_page("/clear")
        r = focus(c, "box")
        if r.get("shown"):
            quiet(t, "a password box shown from the start, typed into", key(c, SECRET))
        else:
            t.ok("a password box shown from the start: no list, nothing to say", True, r)

        # The page makes the box a password's as the first letter lands: not
        # one letter of it said, the list as it was or gone.
        for path, what in [("/late-dots", "dots"), ("/late-type", "type=password")]:
            d = open_page(path)
            focus(d, "box")
            r = key(d, SECRET)
            if r.get("shown"):
                quiet(t, f"a box the page gives {what} on the first letter, typed into", r)
            else:
                t.ok(f"a box the page gives {what} on the first letter: no list, nothing to say",
                     "typed" not in r, r)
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
